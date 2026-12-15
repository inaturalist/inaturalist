# frozen_string_literal: true

require "spec_helper"

# Memoize on, preload off: a page pays only for the flags it reads, once each; GET /feature_flags
# batches its flags into one read.
describe "flag reads during a request", type: :request do
  include Devise::Test::IntegrationHelpers

  let( :flag ) { :client_smoke_test }

  def install( base:, cache: nil )
    Flipper.instance = Flipper.new( FeatureFlagging.build_adapter( base: base, cache: cache ) )
  end

  describe "a page that reads no flag" do
    it "does no flag storage work at all" do
      base = counting_adapter
      install( base: base )
      add_test_flags
      base.reset
      get "/observations"
      expect( response.response_code ).to eq 200
      expect( base.count ).to eq 0
    end

    it "renders when storage raises" do
      allow( Rails.logger ).to receive( :error )
      install( base: raising_adapter )
      get "/observations"
      expect( response.response_code ).to eq 200
    end
  end

  describe "GET /feature_flags" do
    let( :base ) { counting_adapter }

    before do
      install( base: base )
      add_test_flags
      sign_in User.make!
      base.reset
    end

    # flags_for and experiments_for both list features; the Memoizer middleware dedupes the read.
    it "reads the feature list once per request, not once per map" do
      get "/feature_flags"
      expect( base.count( :features ) ).to eq 1
    end

    it "reads every exposed flag's gates in one batch" do
      get "/feature_flags"
      expect( base.count( :get_multi ) ).to eq 1
      expect( base.count( :get ) ).to eq 0
      expect( base.count( :get_all ) ).to eq 0
      batch_keys = base.type( :get_multi ).first.args.first.map( &:key )
      expect( batch_keys ).to match_array %w(client_smoke_test exp_hello_world)
    end

    it "reads the targeting settings once per request, not once per map" do
      expect( FeatureFlagSetting ).to receive( :bucket_by_map ).once.and_call_original
      get "/feature_flags"
    end

    describe "with an installation id" do
      let( :headers ) { { "HTTP_X_INSTALLATION_ID" => SecureRandom.uuid } }

      before do
        add_install_test_flags
        base.reset
      end

      # The signed-in user's actor gate check reuses the batch.
      it "reads no gate outside the batch when signed in" do
        get "/feature_flags", headers: headers
        expect( base.count( :get_multi ) ).to eq 1
        expect( base.count( :get ) ).to eq 0
      end
    end
  end

  describe "GET /feature_flags when no flag exists" do
    let( :base ) { counting_adapter }

    before { install( base: base ) }

    it "reads only the feature list" do
      get "/feature_flags"
      expect( base.count( :features ) ).to eq 1
      expect( base.count( :get ) ).to eq 0
    end
  end

  describe "building the flag map outside a request" do
    let( :base ) { counting_adapter }

    before do
      install( base: base )
      add_test_flags
      base.reset
    end

    # Without the Memoizer nothing keeps the batch, so it would only add a read.
    it "does not preload" do
      FeatureFlagging.flags_for
      expect( base.count( :get_multi ) ).to eq 0
    end
  end

  describe "when storage raises" do
    before do
      allow( Rails.logger ).to receive( :error )
      install( base: raising_adapter )
    end

    it "serves the flag endpoint with empty maps" do
      get "/feature_flags"
      expect( response.response_code ).to eq 200
      expect( JSON.parse( response.body ) ).to eq( "flags" => {}, "experiments" => {} )
    end

    it "logs the failed read" do
      get "/feature_flags"
      expect( Rails.logger ).to have_received( :error ).with( /\[FeatureFlagging\] adapter features failed/ )
    end
  end

  describe "through a shared cache" do
    let( :actor ) { User.make! }

    before do
      install( base: Flipper::Adapters::ActiveRecord.new, cache: ActiveSupport::Cache::MemoryStore.new )
      Flipper.add( flag )
    end

    it "sees a toggle on the very next request" do
      sign_in actor
      get "/feature_flags"
      expect( JSON.parse( response.body )["flags"][flag.to_s] ).to be false
      Flipper.enable_actor( flag, actor )
      get "/feature_flags"
      expect( JSON.parse( response.body )["flags"][flag.to_s] ).to be true
    end
  end
end
