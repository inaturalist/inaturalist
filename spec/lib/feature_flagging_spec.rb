# frozen_string_literal: true

require "spec_helper"

describe FeatureFlagging do
  let( :flag ) { :client_smoke_test }
  let( :experiment ) { :hello_world }
  let( :actor ) { User.make! }

  before { add_test_flags }

  def fake_actors( count )
    klass = Struct.new( :flipper_id )
    ( 1..count ).map {| i | klass.new( "User;#{i}" ) }
  end

  describe "classification by key prefix" do
    it "treats a client_ key as client-visible" do
      expect( FeatureFlagging.kind_of( "client_thing" ) ).to eq :client
      expect( FeatureFlagging.kind_of( :client_thing ) ).to eq :client
    end

    it "treats an exp_ key as an experiment" do
      expect( FeatureFlagging.kind_of( "exp_thing" ) ).to eq :experiment
    end

    it "treats any other key as server-only, without normalizing case" do
      expect( FeatureFlagging.kind_of( "thing" ) ).to eq :server
      expect( FeatureFlagging.kind_of( "Client_thing" ) ).to eq :server
    end

    it "treats a bare prefix as server-only" do
      expect( FeatureFlagging.kind_of( "client_" ) ).to eq :server
      expect( FeatureFlagging.kind_of( "exp_" ) ).to eq :server
    end

    it "derives the experiment name from its flag and back" do
      expect( FeatureFlagging.experiment_name( "exp_hello_world" ) ).to eq :hello_world
      expect( FeatureFlagging.experiment_flag( :hello_world ) ).to eq :exp_hello_world
    end

    it "describes each kind for the admin UI" do
      descriptions = %w(client_a exp_b c).map {| key | FeatureFlagging.description_for( key ) }
      expect( descriptions.uniq.size ).to eq 3
      expect( descriptions[1] ).to include "experiments.b"
    end

    it "lists every existing flag sorted by key" do
      Flipper.add( :aaa )
      expect( FeatureFlagging.feature_keys ).to eq %w(aaa client_smoke_test exp_hello_world server_smoke_test)
    end
  end

  describe "enabled?" do
    it "is false when nothing has been enabled" do
      expect( FeatureFlagging.enabled?( flag, actor ) ).to be false
    end

    it "accepts a string key" do
      Flipper.enable( flag )
      expect( FeatureFlagging.enabled?( flag.to_s, actor ) ).to be true
    end

    it "reads a server-only flag" do
      Flipper.enable( :server_smoke_test )
      expect( FeatureFlagging.enabled?( :server_smoke_test, actor ) ).to be true
    end

    it "is false for a flag that does not exist" do
      allow( Rails.logger ).to receive( :warn )
      expect( FeatureFlagging.enabled?( :not_a_real_flag ) ).to be false
    end

    it "warns once per process for a flag that does not exist" do
      allow( Rails.logger ).to receive( :warn )
      expect( Rails.logger ).to receive( :warn ).with( /not_a_real_flag/ ).once
      2.times { FeatureFlagging.enabled?( :not_a_real_flag ) }
    end

    it "warns again after the warnings are reset" do
      allow( Rails.logger ).to receive( :warn )
      expect( Rails.logger ).to receive( :warn ).with( /not_a_real_flag/ ).twice
      FeatureFlagging.enabled?( :not_a_real_flag )
      FeatureFlagging.reset_unknown_key_warnings
      FeatureFlagging.enabled?( :not_a_real_flag )
    end

    it "sees a flag created at runtime" do
      allow( Rails.logger ).to receive( :warn )
      expect( FeatureFlagging.enabled?( :client_new ) ).to be false
      Flipper.enable( :client_new )
      expect( FeatureFlagging.enabled?( :client_new ) ).to be true
    end

    it "raises for an actor that cannot be bucketed" do
      expect { FeatureFlagging.enabled?( flag, Object.new ) }.to raise_error ArgumentError
    end

    it "fails closed when the adapter raises" do
      allow( Flipper ).to receive( :enabled? ).and_raise( ActiveRecord::StatementInvalid, "boom" )
      expect( FeatureFlagging.enabled?( flag, actor ) ).to be false
    end

    it "logs when it fails closed" do
      allow( Flipper ).to receive( :enabled? ).and_raise( ActiveRecord::StatementInvalid, "boom" )
      expect( Rails.logger ).to receive( :error ).with( /#{flag}/ )
      FeatureFlagging.enabled?( flag, actor )
    end
  end

  describe "actor resolution" do
    it "buckets a user by a stable flipper_id" do
      expect( actor.flipper_id ).to eq "User;#{actor.id}"
    end

    it "treats a boolean gate as on for anonymous callers" do
      Flipper.enable( flag )
      expect( FeatureFlagging.enabled?( flag ) ).to be true
    end

    it "does not apply an actor gate to anonymous callers" do
      Flipper.enable_actor( flag, actor )
      expect( FeatureFlagging.enabled?( flag ) ).to be false
      expect( FeatureFlagging.enabled?( flag, actor ) ).to be true
    end

    it "does not apply a percentage gate to anonymous callers" do
      Flipper.enable_percentage_of_actors( flag, 100 )
      expect( FeatureFlagging.enabled?( flag ) ).to be false
    end

    it "applies the admins group" do
      Flipper.enable_group( flag, :admins )
      expect( FeatureFlagging.enabled?( flag, User.make! ) ).to be false
      expect( FeatureFlagging.enabled?( flag, make_admin ) ).to be true
    end

    # Logged-out mobile shares User(id: -1); guards prevent percentage gate misfires.
    describe "the shared anonymous user" do
      let( :anonymous_user ) do
        User.new( id: Devise::Strategies::ApplicationJsonWebToken::ANONYMOUS_USER_ID,
          login: "anonymous" )
      end

      it "is recognized as anonymous" do
        expect( anonymous_user.anonymous? ).to be true
        expect( anonymous_user.flipper_id ).to eq "User;-1"
      end

      it "resolves like no actor at all" do
        Flipper.enable( flag )
        expect( FeatureFlagging.enabled?( flag, anonymous_user ) ).to be true
        Flipper.disable( flag )
        expect( FeatureFlagging.enabled?( flag, anonymous_user ) ).to be false
      end

      it "does not pick up an actor gate on its own flipper_id" do
        Flipper.enable_actor( flag, anonymous_user )
        expect( FeatureFlagging.enabled?( flag, anonymous_user ) ).to be false
      end

      it "does not pick up a percentage gate" do
        Flipper.enable_percentage_of_actors( flag, 100 )
        expect( FeatureFlagging.enabled?( flag, anonymous_user ) ).to be false
      end

      it "is never assigned an experiment variant" do
        Flipper.enable( FeatureFlagging.experiment_flag( experiment ) )
        expect( FeatureFlagging.variant( experiment, anonymous_user ) ).to be_nil
      end
    end
  end

  describe "flags_for" do
    it "returns a boolean for every client flag, sorted by key" do
      Flipper.add( :client_zzz )
      Flipper.add( :client_aaa )
      map = FeatureFlagging.flags_for( actor )
      expect( map.keys ).to eq %i[client_aaa client_smoke_test client_zzz]
      expect( map.values ).to all( be false )
    end

    it "excludes server-only and experiment flags" do
      expect( FeatureFlagging.flags_for( actor ).keys ).to eq [flag]
    end

    it "reflects an enabled flag" do
      Flipper.enable_actor( flag, actor )
      expect( FeatureFlagging.flags_for( actor )[flag] ).to be true
      expect( FeatureFlagging.flags_for( nil )[flag] ).to be false
    end

    it "sees a flag created at runtime" do
      expect( FeatureFlagging.flags_for( actor ) ).not_to have_key :client_new
      Flipper.add( :client_new )
      expect( FeatureFlagging.flags_for( actor ) ).to have_key :client_new
    end

    it "is empty when no client flags exist" do
      Flipper.remove( flag )
      expect( FeatureFlagging.flags_for( actor ) ).to eq( {} )
    end

    it "serializes to a JSON object of booleans" do
      parsed = JSON.parse( FeatureFlagging.flags_for( actor ).to_json )
      expect( parsed ).to eq( "client_smoke_test" => false )
    end
  end

  describe "variant" do
    before { Flipper.enable( FeatureFlagging.experiment_flag( experiment ) ) }

    it "returns nil when the experiment flag is off" do
      Flipper.disable( FeatureFlagging.experiment_flag( experiment ) )
      expect( FeatureFlagging.variant( experiment, actor ) ).to be_nil
    end

    it "returns one of the variants" do
      expect( FeatureFlagging::VARIANTS ).to include FeatureFlagging.variant( experiment, actor )
    end

    it "is stable for the same actor" do
      first = FeatureFlagging.variant( experiment, actor )
      expect( 3.times.map { FeatureFlagging.variant( experiment, actor ) } ).to all( eq first )
    end

    it "returns nil for anonymous callers" do
      expect( FeatureFlagging.variant( experiment, nil ) ).to be_nil
    end

    it "is nil and warns for an experiment whose flag does not exist" do
      allow( Rails.logger ).to receive( :warn )
      expect( FeatureFlagging.variant( :not_a_real_experiment, actor ) ).to be_nil
      expect( Rails.logger ).to have_received( :warn ).with( /exp_not_a_real_experiment/ )
    end

    it "splits actors roughly evenly across variants" do
      counts = fake_actors( 1000 ).
        map {| a | FeatureFlagging.variant( experiment, a ) }.
        tally
      expect( counts.keys ).to match_array FeatureFlagging::VARIANTS
      counts.each_value {| n | expect( n ).to be_between( 400, 600 ) }
    end

    # Regression: CRC32 linearity caused perfect anti-correlation (0% cross-test agreement).
    it "assigns variants independently of other experiments" do
      other = :hello_world_two
      Flipper.enable( FeatureFlagging.experiment_flag( other ) )
      actors = fake_actors( 1000 )
      agreements = actors.count do | a |
        FeatureFlagging.variant( experiment, a ) == FeatureFlagging.variant( other, a )
      end
      expect( agreements ).to be_between( 420, 580 )
    end
  end

  describe "experiments_for" do
    it "returns a variant per experiment flag, keyed by experiment name" do
      Flipper.enable( FeatureFlagging.experiment_flag( experiment ) )
      map = FeatureFlagging.experiments_for( actor )
      expect( map.keys ).to eq [experiment]
      expect( map[experiment] ).to be_present
    end

    it "returns nil variants when the experiment flags are off" do
      expect( FeatureFlagging.experiments_for( actor ).values ).to all( be_nil )
    end

    it "sees an experiment created at runtime" do
      Flipper.add( :exp_brand_new )
      expect( FeatureFlagging.experiments_for( actor ).keys ).to eq %i[brand_new hello_world]
    end

    it "is empty when no experiments exist" do
      Flipper.remove( FeatureFlagging.experiment_flag( experiment ) )
      expect( FeatureFlagging.experiments_for( actor ) ).to eq( {} )
    end
  end

  describe "under adapter failure" do
    before do
      allow( Rails.logger ).to receive( :error )
      allow( Rails.logger ).to receive( :warn )
      Flipper.instance = Flipper.new( FeatureFlagging::FailClosedAdapter.new( raising_adapter ) )
    end

    it "reads every flag as off" do
      expect( FeatureFlagging.enabled?( flag, actor ) ).to be false
    end

    it "sends no flags or experiments rather than raising" do
      expect( FeatureFlagging.flags_for( actor ) ).to eq( {} )
      expect( FeatureFlagging.experiments_for( actor ) ).to eq( {} )
    end
  end

  describe "percentage of actors rollout" do
    let( :actors ) { fake_actors( 500 ) }

    def enabled_ids
      actors.select {| a | FeatureFlagging.enabled?( flag, a ) }.map( &:flipper_id )
    end

    it "is deterministic across repeated evaluations" do
      Flipper.enable_percentage_of_actors( flag, 25 )
      expect( enabled_ids ).to eq enabled_ids
    end

    it "enables roughly the requested percentage" do
      Flipper.enable_percentage_of_actors( flag, 25 )
      expect( enabled_ids.size ).to be_between( 100, 150 )
    end

    it "only ever adds actors as the percentage rises" do
      Flipper.enable_percentage_of_actors( flag, 10 )
      at_ten = enabled_ids
      Flipper.enable_percentage_of_actors( flag, 30 )
      at_thirty = enabled_ids
      expect( at_ten ).not_to be_empty
      expect( at_thirty.size ).to be > at_ten.size
      expect( at_ten - at_thirty ).to be_empty
    end

    it "removes everyone when rolled back" do
      Flipper.enable_percentage_of_actors( flag, 50 )
      expect( enabled_ids ).not_to be_empty
      Flipper.disable( flag )
      expect( enabled_ids ).to be_empty
    end
  end

  # Logged-out apps send X-Installation-ID; flags set to bucket by installation use it, so logging in
  # changes nothing.
  describe "installation-targeted flags" do
    let( :installation_id ) { SecureRandom.uuid }
    let( :install_flag ) { :client_smoke_test_by_install }
    let( :install_experiment ) { :hello_world_by_install }
    let( :anonymous_user ) do
      User.new( id: Devise::Strategies::ApplicationJsonWebToken::ANONYMOUS_USER_ID, login: "anonymous" )
    end

    before { add_install_test_flags }

    # Seeded so the distribution and "includes both results" expectations can't flake.
    def installation_ids( count, seed: 1396 )
      random = Random.new( seed )
      Array.new( count ) { random.uuid }
    end

    # What an admin types into Flipper UI's actor field.
    def installation_actor( id )
      Flipper::Actor.new( "Installation;#{id}" )
    end

    describe "bucket_by" do
      it "is :installation for a flag whose setting says so" do
        expect( FeatureFlagging.bucket_by( install_flag ) ).to eq :installation
        expect( FeatureFlagging.bucket_by( "exp_hello_world_by_install" ) ).to eq :installation
      end

      it "is :user for a flag with no setting" do
        expect( FeatureFlagging.bucket_by( flag ) ).to eq :user
        expect( FeatureFlagging.bucket_by( :exp_hello_world ) ).to eq :user
      end

      it "is :user for a server-only key, without reading the settings" do
        expect( FeatureFlagSetting ).not_to receive( :bucket_by_map )
        expect( FeatureFlagging.bucket_by( :server_smoke_test ) ).to eq :user
      end

      # The retired naming rule: install_ after the prefix used to mean "bucket by installation".
      it "gives install_ in a key no meaning" do
        Flipper.add( :client_install_thing )
        Flipper.enable_percentage_of_actors( :client_install_thing, 100 )
        expect( FeatureFlagging.bucket_by( :client_install_thing ) ).to eq :user
        expect( FeatureFlagging.enabled?( :client_install_thing, actor ) ).to be true
        expect( FeatureFlagging.enabled?( :client_install_thing, nil, installation_id: installation_id ) ).
          to be false
      end

      it "describes the targeting for the admin UI" do
        expect( FeatureFlagging.description_for( install_flag ) ).to include "buckets by app installation"
        expect( FeatureFlagging.description_for( flag ) ).to include "buckets by account"
        expect( FeatureFlagging.description_for( :server_smoke_test ) ).not_to include "buckets by"
      end

      it "links the description to the flag's row on the admin page" do
        expect( FeatureFlagging.description_for( flag ) ).to include %(href="/admin/feature_flags#client_smoke_test")
        expect( FeatureFlagging.description_for( "client_a b" ) ).to include %(href="/admin/feature_flags#client_a%20b")
        expect( FeatureFlagging.description_for( :server_smoke_test ) ).not_to include "href"
      end

      it "reads the settings once for a whole flag or experiment map" do
        expect( FeatureFlagSetting ).to receive( :bucket_by_map ).twice.and_call_original
        FeatureFlagging.flags_for( actor, installation_id: installation_id )
        FeatureFlagging.experiments_for( actor, installation_id: installation_id )
      end
    end

    describe "bucket_by_locked?" do
      it "is false until the flag has a gate, and again once it is disabled" do
        expect( FeatureFlagging.bucket_by_locked?( flag ) ).to be false
        Flipper.enable_actor( flag, actor )
        expect( FeatureFlagging.bucket_by_locked?( flag ) ).to be true
        Flipper.disable( flag )
        expect( FeatureFlagging.bucket_by_locked?( flag ) ).to be false
      end

      it "is true when the gates can't be read" do
        Flipper.instance = Flipper.new( raising_adapter )
        expect( FeatureFlagging.bucket_by_locked?( flag ) ).to be true
      end
    end

    describe "when the settings can't be read" do
      before do
        allow( Rails.logger ).to receive( :error )
        allow( FeatureFlagSetting ).to receive( :bucket_by_map ).and_raise( IOError, "cache exploded" )
        [flag, install_flag, :server_smoke_test, :exp_hello_world].each {| key | Flipper.enable( key ) }
      end

      # Guessing "user" would move installation-targeted flags to user buckets for the outage.
      it "reads every client flag as off and every experiment as not enrolled" do
        expect( FeatureFlagging.flags_for( actor, installation_id: installation_id ).values ).to eq [false, false]
        expect( FeatureFlagging.experiments_for( actor, installation_id: installation_id ).values ).to eq [nil, nil]
        expect( FeatureFlagging.enabled?( flag, actor ) ).to be false
        expect( FeatureFlagging.variant( experiment, actor ) ).to be_nil
      end

      it "still evaluates server-only flags" do
        expect( FeatureFlagging.enabled?( :server_smoke_test, actor ) ).to be true
      end

      it "logs the failure" do
        FeatureFlagging.enabled?( flag, actor )
        expect( Rails.logger ).to have_received( :error ).with( /feature flag settings/ )
      end
    end

    # The deploy → migrate window: with no table, no flag can bucket by installation yet.
    describe "before the feature_flag_settings table exists" do
      before do
        allow( FeatureFlagSetting ).to receive( :bucket_by_map ) do
          raise PG::UndefinedTable, 'relation "feature_flag_settings" does not exist'
        rescue PG::UndefinedTable
          raise ActiveRecord::StatementInvalid, "PG::UndefinedTable"
        end
      end

      it "keeps evaluating every flag by account, without logging an error" do
        expect( Rails.logger ).not_to receive( :error )
        Flipper.enable_percentage_of_actors( flag, 100 )
        Flipper.enable( :exp_hello_world )
        expect( FeatureFlagging.flags_for( actor )[flag] ).to be true
        expect( FeatureFlagging.variant( experiment, actor ) ).not_to be_nil
        expect( FeatureFlagging.bucket_by( install_flag ) ).to eq :user
      end
    end

    describe "installation ids" do
      it "accepts a uuid in either case" do
        expect( FeatureFlagging.valid_installation_id?( installation_id ) ).to be true
        expect( FeatureFlagging.valid_installation_id?( installation_id.upcase ) ).to be true
      end

      it "rejects anything else" do
        [nil, "", "installation123", "#{installation_id}\nx", " #{installation_id}", "#{installation_id}0"].
          each do | value |
          expect( FeatureFlagging.valid_installation_id?( value ) ).to be( false ), value.inspect
        end
      end

      it "buckets by pinned flipper ids" do
        request = FeatureFlagging::RequestActor.new( actor, installation_id )
        expect( request.bucketed_by( :installation ).flipper_id ).to eq "Installation;#{installation_id}"
        expect( request.bucketed_by( :user ).flipper_id ).to eq "User;#{actor.id}"
        expect( request.identities.map( &:flipper_id ) ).to eq ["User;#{actor.id}", "Installation;#{installation_id}"]
      end

      # iOS ids are uppercase, Android ids lowercase; logs and the DB keep each as sent.
      it "uses the id as sent, so a gate pasted from logs matches and case is not folded" do
        upper = installation_id.upcase
        expect( FeatureFlagging::RequestActor.new( nil, upper ).bucketed_by( :installation ).flipper_id ).
          to eq "Installation;#{upper}"
        Flipper.enable_actor( install_flag, installation_actor( upper ) )
        expect( FeatureFlagging.enabled?( install_flag, nil, installation_id: upper ) ).to be true
        expect( FeatureFlagging.enabled?( install_flag, nil, installation_id: installation_id ) ).to be false
      end

      it "has no bucketing actor for a missing identity" do
        expect( FeatureFlagging::RequestActor.new( nil, installation_id ).bucketed_by( :user ) ).to be_nil
        expect( FeatureFlagging::RequestActor.new( actor, nil ).bucketed_by( :installation ) ).to be_nil
      end
    end

    describe "a logged-out app" do
      it "picks up a percentage gate" do
        Flipper.enable_percentage_of_actors( install_flag, 100 )
        expect( FeatureFlagging.enabled?( install_flag, nil, installation_id: installation_id ) ).to be true
        expect( FeatureFlagging.enabled?( install_flag, anonymous_user, installation_id: installation_id ) ).
          to be true
      end

      it "picks up an actor gate on its installation" do
        Flipper.enable_actor( install_flag, installation_actor( installation_id ) )
        expect( FeatureFlagging.enabled?( install_flag, nil, installation_id: installation_id ) ).to be true
        expect( FeatureFlagging.enabled?( install_flag, nil, installation_id: SecureRandom.uuid ) ).to be false
      end

      # Pinned: changing the seed "<experiment>:<flipper_id>" would reshuffle every installation.
      it "is assigned a variant from the experiment name and its installation id" do
        Flipper.enable( FeatureFlagging.experiment_flag( install_experiment ) )
        bucket = Digest::MD5.hexdigest( "#{install_experiment}:Installation;#{installation_id}" )[0, 8].to_i( 16 )
        expect( FeatureFlagging.variant( install_experiment, nil, installation_id: installation_id ) ).
          to eq FeatureFlagging::VARIANTS[bucket % FeatureFlagging::VARIANTS.size]
      end

      it "is still not bucketed for a user-scoped flag" do
        Flipper.enable_percentage_of_actors( flag, 100 )
        Flipper.enable( FeatureFlagging.experiment_flag( experiment ) )
        expect( FeatureFlagging.enabled?( flag, anonymous_user, installation_id: installation_id ) ).to be false
        expect( FeatureFlagging.variant( experiment, nil, installation_id: installation_id ) ).to be_nil
      end
    end

    describe "without a valid installation id" do
      it "has no actor for an installation-targeted flag, signed in or not" do
        Flipper.enable_percentage_of_actors( install_flag, 100 )
        expect( FeatureFlagging.enabled?( install_flag ) ).to be false
        expect( FeatureFlagging.enabled?( install_flag, actor ) ).to be false
        expect( FeatureFlagging.enabled?( install_flag, actor, installation_id: "installation123" ) ).to be false
      end

      it "still follows the boolean gate" do
        Flipper.enable( install_flag )
        expect( FeatureFlagging.enabled?( install_flag ) ).to be true
      end
    end

    # WEB-1396 scenario 2: logging in must not move an installation to another bucket.
    describe "logging in" do
      let( :ids ) { installation_ids( 200 ) }

      it "keeps every installation's percentage result" do
        Flipper.enable_percentage_of_actors( install_flag, 50 )
        results = [nil, anonymous_user, actor].map do | caller |
          ids.map {| id | FeatureFlagging.enabled?( install_flag, caller, installation_id: id ) }
        end
        expect( results[0] ).to include( true, false )
        expect( results.uniq.size ).to eq 1
      end

      it "keeps every installation's variant" do
        Flipper.enable( FeatureFlagging.experiment_flag( install_experiment ) )
        results = [nil, anonymous_user, actor].map do | caller |
          ids.map {| id | FeatureFlagging.variant( install_experiment, caller, installation_id: id ) }
        end
        expect( results[0] ).to include( *FeatureFlagging::VARIANTS )
        expect( results.uniq.size ).to eq 1
      end
    end

    describe "a signed-in app" do
      it "still matches an actor gate on the user" do
        Flipper.enable_actor( install_flag, actor )
        expect( FeatureFlagging.enabled?( install_flag, actor, installation_id: installation_id ) ).to be true
        expect( FeatureFlagging.enabled?( install_flag, nil, installation_id: installation_id ) ).to be false
      end

      it "still matches the admins group" do
        Flipper.enable_group( install_flag, :admins )
        expect( FeatureFlagging.enabled?( install_flag, make_admin, installation_id: installation_id ) ).to be true
        expect( FeatureFlagging.enabled?( install_flag, actor, installation_id: installation_id ) ).to be false
        expect( FeatureFlagging.enabled?( install_flag, nil, installation_id: installation_id ) ).to be false
      end

      it "buckets a user-scoped flag by the user, ignoring the installation" do
        Flipper.enable( FeatureFlagging.experiment_flag( experiment ) )
        Flipper.enable_actor( flag, actor )
        expect( FeatureFlagging.enabled?( flag, actor, installation_id: installation_id ) ).to be true
        installation_ids( 20 ).each do | id |
          expect( FeatureFlagging.variant( experiment, actor, installation_id: id ) ).
            to eq FeatureFlagging.variant( experiment, actor )
        end
      end
    end

    # Flipper only sees the key's bucketing id, so the other identity is matched separately.
    describe "targeting the identity a key does not bucket by" do
      it "enables a user-scoped flag for a targeted installation, logged in or out" do
        Flipper.enable_actor( flag, installation_actor( installation_id ) )
        expect( FeatureFlagging.enabled?( flag, nil, installation_id: installation_id ) ).to be true
        expect( FeatureFlagging.enabled?( flag, actor, installation_id: installation_id ) ).to be true
        expect( FeatureFlagging.enabled?( flag, nil, installation_id: SecureRandom.uuid ) ).to be false
        expect( FeatureFlagging.enabled?( flag, actor ) ).to be false
      end

      it "enables an installation-targeted flag for a targeted user without the app header" do
        Flipper.enable_actor( install_flag, actor )
        expect( FeatureFlagging.enabled?( install_flag, actor ) ).to be true
        expect( FeatureFlagging.flags_for( actor )[install_flag] ).to be true
        expect( FeatureFlagging.enabled?( install_flag, User.make! ) ).to be false
      end

      it "enables an installation-targeted flag for admins without the app header" do
        Flipper.enable_group( install_flag, :admins )
        expect( FeatureFlagging.enabled?( install_flag, make_admin ) ).to be true
        expect( FeatureFlagging.enabled?( install_flag, actor ) ).to be false
      end

      it "enrolls a targeted installation in a user experiment but only assigns a variant when signed in" do
        Flipper.enable_actor( FeatureFlagging.experiment_flag( experiment ), installation_actor( installation_id ) )
        expect( FeatureFlagging.variant( experiment, nil, installation_id: installation_id ) ).to be_nil
        assigned = FeatureFlagging.variant( experiment, actor, installation_id: installation_id )
        expect( FeatureFlagging::VARIANTS ).to include assigned
        Flipper.enable( FeatureFlagging.experiment_flag( experiment ) )
        expect( assigned ).to eq FeatureFlagging.variant( experiment, actor )
      end

      it "enrolls a targeted user in an installation experiment but only assigns a variant with the header" do
        Flipper.enable_actor( FeatureFlagging.experiment_flag( install_experiment ), actor )
        expect( FeatureFlagging.variant( install_experiment, actor ) ).to be_nil
        expect( FeatureFlagging.variant( install_experiment, nil, installation_id: installation_id ) ).to be_nil
        assigned = FeatureFlagging.variant( install_experiment, actor, installation_id: installation_id )
        expect( FeatureFlagging::VARIANTS ).to include assigned
        Flipper.enable( FeatureFlagging.experiment_flag( install_experiment ) )
        expect( assigned ).to eq FeatureFlagging.variant( install_experiment, nil, installation_id: installation_id )
      end

      it "enrolls admins in an installation experiment but only assigns a variant with the header" do
        Flipper.enable_group( FeatureFlagging.experiment_flag( install_experiment ), :admins )
        admin = make_admin
        expect( FeatureFlagging.variant( install_experiment, admin ) ).to be_nil
        expect( FeatureFlagging::VARIANTS ).
          to include FeatureFlagging.variant( install_experiment, admin, installation_id: installation_id )
      end

      it "does not let a targeted identity widen a percentage gate" do
        Flipper.enable_percentage_of_actors( flag, 100 )
        Flipper.enable_percentage_of_actors( install_flag, 100 )
        expect( FeatureFlagging.enabled?( flag, nil, installation_id: installation_id ) ).to be false
        expect( FeatureFlagging.enabled?( install_flag, actor ) ).to be false
      end
    end

    it "splits installations roughly evenly across variants" do
      Flipper.enable( FeatureFlagging.experiment_flag( install_experiment ) )
      counts = installation_ids( 1000 ).
        map {| id | FeatureFlagging.variant( install_experiment, nil, installation_id: id ) }.
        tally
      expect( counts.keys ).to match_array FeatureFlagging::VARIANTS
      counts.each_value {| n | expect( n ).to be_between( 400, 600 ) }
    end

    it "enables roughly the requested percentage of installations" do
      Flipper.enable_percentage_of_actors( install_flag, 25 )
      enabled = installation_ids( 500 ).count do | id |
        FeatureFlagging.enabled?( install_flag, nil, installation_id: id )
      end
      expect( enabled ).to be_between( 100, 150 )
    end

    it "resolves both kinds in the client maps" do
      Flipper.enable_percentage_of_actors( install_flag, 100 )
      Flipper.enable_percentage_of_actors( flag, 100 )
      Flipper.enable( FeatureFlagging.experiment_flag( install_experiment ) )
      Flipper.enable( FeatureFlagging.experiment_flag( experiment ) )
      flags = FeatureFlagging.flags_for( nil, installation_id: installation_id )
      experiments = FeatureFlagging.experiments_for( nil, installation_id: installation_id )
      expect( flags ).to eq( client_smoke_test_by_install: true, client_smoke_test: false )
      expect( experiments[experiment] ).to be_nil
      expect( FeatureFlagging::VARIANTS ).to include experiments[install_experiment]
    end
  end

  describe "locale groups" do
    let( :installation_id ) { SecureRandom.uuid }
    let( :install_flag ) { :client_smoke_test_by_install }
    let( :install_experiment ) { :hello_world_by_install }

    before { add_install_test_flags }

    def enabled_in?( locale, key = flag, user = actor, installation_id: nil )
      FeatureFlagging.enabled?( key, user, installation_id: installation_id, locale: locale )
    end

    it "registers admins, locale_en and locale_not_en as Flipper groups" do
      expect( Flipper.group_exists?( :locale_en ) ).to be true
      expect( Flipper.group_exists?( :locale_not_en ) ).to be true
      expect( Flipper.group_exists?( :admins ) ).to be true
    end

    it "defines every group in register_groups" do
      allow( Flipper ).to receive( :group_exists? ).and_return( false )
      allow( Flipper ).to receive( :register )
      FeatureFlagging.register_groups
      %i[admins locale_en locale_not_en].each do | group |
        expect( Flipper ).to have_received( :register ).with( group )
      end
    end

    it "skips groups that are already registered" do
      expect { FeatureFlagging.register_groups }.not_to change( Flipper, :group_names )
    end

    it "matches English and its regional variants to locale_en" do
      %w(en en-GB en-US en-CA).each do | l |
        expect( FeatureFlagging.locale_in_group?( :locale_en, l ) ).to be( true ), l
      end
      [nil, "", "fr", "pt-BR", "eng", "enx"].each do | l |
        expect( FeatureFlagging.locale_in_group?( :locale_en, l ) ).to be( false ), l.inspect
      end
    end

    it "matches every other non-blank locale to locale_not_en" do
      %w(fr pt-BR zh-TW es-MX).each do | l |
        expect( FeatureFlagging.locale_in_group?( :locale_not_en, l ) ).to be( true ), l
      end
      [nil, "", "en", "en-GB"].each do | l |
        expect( FeatureFlagging.locale_in_group?( :locale_not_en, l ) ).to be( false ), l.inspect
      end
    end

    it "accepts symbol locales like I18n.locale" do
      expect( FeatureFlagging.locale_in_group?( :locale_en, :"en-GB" ) ).to be true
    end

    describe "locale_en" do
      before { Flipper.enable_group( flag, :locale_en ) }

      it "enables a flag for a signed-in user in English only" do
        expect( enabled_in?( "en" ) ).to be true
        expect( enabled_in?( "en-GB" ) ).to be true
        expect( enabled_in?( "fr" ) ).to be false
        expect( enabled_in?( "pt-BR" ) ).to be false
        expect( enabled_in?( nil ) ).to be false
      end

      it "enables a user-scoped flag for a logged-out app" do
        expect( enabled_in?( "en", flag, nil, installation_id: installation_id ) ).to be true
        expect( enabled_in?( "fr", flag, nil, installation_id: installation_id ) ).to be false
      end

      it "enables a flag for a logged-out request with no identity at all" do
        expect( enabled_in?( "en", flag, nil ) ).to be true
        expect( enabled_in?( "fr", flag, nil ) ).to be false
      end

      it "treats the shared anonymous user as logged out" do
        anonymous = User.new( id: Devise::Strategies::ApplicationJsonWebToken::ANONYMOUS_USER_ID )
        expect( enabled_in?( "en", flag, anonymous ) ).to be true
        expect( enabled_in?( "fr", flag, anonymous ) ).to be false
      end

      it "enables an installation-targeted flag with or without the app header" do
        Flipper.enable_group( install_flag, :locale_en )
        expect( enabled_in?( "en", install_flag, nil, installation_id: installation_id ) ).to be true
        expect( enabled_in?( "en", install_flag, actor ) ).to be true
        expect( enabled_in?( "fr", install_flag, nil, installation_id: installation_id ) ).to be false
      end

      it "reports the flag in the client map for that locale only" do
        expect( FeatureFlagging.flags_for( nil, locale: "en" )[flag] ).to be true
        expect( FeatureFlagging.flags_for( nil, locale: "fr" )[flag] ).to be false
      end

      it "defaults to I18n.locale" do
        I18n.with_locale( :en ) { expect( FeatureFlagging.enabled?( flag, actor ) ).to be true }
        I18n.with_locale( :fr ) { expect( FeatureFlagging.enabled?( flag, actor ) ).to be false }
      end
    end

    describe "locale_not_en" do
      before { Flipper.enable_group( flag, :locale_not_en ) }

      it "enables a flag for every non-English locale" do
        expect( enabled_in?( "fr" ) ).to be true
        expect( enabled_in?( "zh-TW", flag, nil ) ).to be true
        expect( enabled_in?( "en" ) ).to be false
        expect( enabled_in?( "en-GB", flag, nil ) ).to be false
        expect( enabled_in?( nil ) ).to be false
      end
    end

    it "enables a flag for any locale when both groups are on" do
      Flipper.enable_group( flag, :locale_en )
      Flipper.enable_group( flag, :locale_not_en )
      %w(en en-GB fr pt-BR).each {| l | expect( enabled_in?( l, flag, nil ) ).to be( true ), l }
    end

    describe "experiments" do
      it "enrolls an English logged-out installation in an installation experiment" do
        Flipper.enable_group( FeatureFlagging.experiment_flag( install_experiment ), :locale_en )
        en = FeatureFlagging.variant( install_experiment, nil, installation_id: installation_id, locale: "en" )
        expect( FeatureFlagging::VARIANTS ).to include en
        expect( FeatureFlagging.variant( install_experiment, nil, installation_id: installation_id, locale: "fr" ) ).
          to be_nil
        Flipper.enable( FeatureFlagging.experiment_flag( install_experiment ) )
        expect( FeatureFlagging.variant( install_experiment, nil, installation_id: installation_id ) ).to eq en
      end

      it "still needs a user to assign a variant in a user experiment" do
        Flipper.enable_group( FeatureFlagging.experiment_flag( experiment ), :locale_en )
        expect( FeatureFlagging.variant( experiment, nil, installation_id: installation_id, locale: "en" ) ).to be_nil
        expect( FeatureFlagging::VARIANTS ).to include FeatureFlagging.variant( experiment, actor, locale: "en" )
        expect( FeatureFlagging.experiments_for( actor, locale: "fr" )[experiment] ).to be_nil
      end
    end

    it "never hands a request without an identity to a percentage gate" do
      Flipper.enable_percentage_of_actors( flag, 100 )
      expect( enabled_in?( "en", flag, nil ) ).to be false
    end

    it "adds a locale group to a percentage gate instead of narrowing it" do
      Flipper.enable_group( flag, :locale_en )
      Flipper.enable_percentage_of_actors( flag, 100 )
      expect( enabled_in?( "fr" ) ).to be true
      Flipper.enable_percentage_of_actors( flag, 0 )
      expect( enabled_in?( "en" ) ).to be true
      expect( enabled_in?( "fr" ) ).to be false
    end
  end

  describe "the ActiveRecord adapter" do
    let( :ar_flipper ) { Flipper.new( FeatureFlagging.build_adapter( cache: nil ) ) }

    it "reads back through the stack" do
      expect( ar_flipper.enabled?( flag ) ).to be false
      ar_flipper.enable( flag )
      expect( ar_flipper.enabled?( flag ) ).to be true
    end

    it "persists a percentage gate to flipper_gates" do
      ar_flipper.enable_percentage_of_actors( flag, 42 )
      gates = ActiveRecord::Base.connection.select_all(
        ActiveRecord::Base.sanitize_sql_array(
          ["SELECT key, value FROM flipper_gates WHERE feature_key = ?", flag.to_s]
        )
      ).to_a
      expect( gates ).to eq [{ "key" => "percentage_of_actors", "value" => "42" }]
    end

    it "persists an actor gate to flipper_gates" do
      ar_flipper.enable_actor( flag, actor )
      values = ActiveRecord::Base.connection.select_values(
        ActiveRecord::Base.sanitize_sql_array(
          ["SELECT value FROM flipper_gates WHERE feature_key = ? AND key = ?", flag.to_s, "actors"]
        )
      )
      expect( values ).to eq ["User;#{actor.id}"]
    end

    it "registers the feature in flipper_features" do
      ar_flipper.enable( flag )
      keys = ActiveRecord::Base.connection.select_values( "SELECT key FROM flipper_features" )
      expect( keys ).to eq [flag.to_s]
    end
  end
end
