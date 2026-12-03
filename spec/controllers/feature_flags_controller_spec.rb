# frozen_string_literal: true

require "spec_helper"

# Specs pin response shape; mobile and Node API are built against it.
describe "GET /feature_flags", type: :request do
  include Devise::Test::IntegrationHelpers

  let( :flag ) { :client_smoke_test }

  before { add_test_flags }

  def body
    JSON.parse( response.body )
  end

  describe "the response shape" do
    it "returns flags and experiments" do
      get "/feature_flags"
      expect( response.response_code ).to eq 200
      expect( body.keys ).to match_array %w(flags experiments)
    end

    it "returns a boolean for every client flag" do
      get "/feature_flags"
      expect( body["flags"].keys ).to match_array %w(client_smoke_test)
      expect( body["flags"].values ).to all( be_in( [true, false] ) )
    end

    it "omits server-only flags" do
      get "/feature_flags"
      expect( body["flags"] ).not_to have_key "server_smoke_test"
    end

    it "returns a key for every experiment, null when unenrolled" do
      get "/feature_flags"
      expect( body["experiments"].keys ).to match_array %w(hello_world)
      expect( body["experiments"].values ).to all( be_nil )
    end

    it "includes a flag created at runtime on the next request" do
      get "/feature_flags"
      expect( body["flags"] ).not_to have_key "client_brand_new"
      Flipper.add( :client_brand_new )
      get "/feature_flags"
      expect( body["flags"] ).to include( "client_brand_new" => false )
    end

    it "returns empty maps when no flags exist" do
      Flipper.instance = Flipper.new( Flipper::Adapters::Memory.new )
      get "/feature_flags"
      expect( body ).to eq( "flags" => {}, "experiments" => {} )
    end

    # A shared cache would serve one user's flags to another.
    it "marks the response as privately cacheable only" do
      get "/feature_flags"
      expect( response.headers["Cache-Control"] ).to include "private"
      expect( response.headers["Cache-Control"] ).not_to include "public"
    end
  end

  describe "an anonymous caller" do
    it "gets a 200 rather than a 401" do
      get "/feature_flags"
      expect( response.response_code ).to eq 200
    end

    it "sees every flag off" do
      get "/feature_flags"
      expect( body["flags"].values ).to all( be false )
    end

    it "does not inherit another actor's gate" do
      Flipper.enable_actor( flag, User.make! )
      get "/feature_flags"
      expect( body["flags"][flag.to_s] ).to be false
    end

    it "does see a fully enabled flag" do
      Flipper.enable( flag )
      get "/feature_flags"
      expect( body["flags"][flag.to_s] ).to be true
    end
  end

  describe "a caller with a session" do
    let( :user ) { User.make! }

    before { sign_in user }

    it "resolves an actor gate" do
      Flipper.enable_actor( flag, user )
      get "/feature_flags"
      expect( body["flags"][flag.to_s] ).to be true
    end

    it "resolves a percentage gate consistently across requests" do
      Flipper.enable_percentage_of_actors( flag, 50 )
      values = 5.times.map do
        get "/feature_flags"
        body["flags"][flag.to_s]
      end
      expect( values.uniq.size ).to eq 1
    end

    it "reports an assigned variant once enrolled" do
      Flipper.enable( FeatureFlagging.experiment_flag( :hello_world ) )
      get "/feature_flags"
      expect( body["experiments"]["hello_world"] ).to be_in %w(control treatment)
    end
  end

  describe "a caller with a user JWT" do
    let( :user ) { User.make! }

    def jwt_headers( for_user )
      { "HTTP_AUTHORIZATION" => JsonWebToken.encode( user_id: for_user.id ) }
    end

    it "resolves flags for the token's user" do
      Flipper.enable_actor( flag, user )
      get "/feature_flags", headers: jwt_headers( user )
      expect( body["flags"][flag.to_s] ).to be true
    end

    it "does not resolve another user's gate" do
      Flipper.enable_actor( flag, User.make! )
      get "/feature_flags", headers: jwt_headers( user )
      expect( body["flags"][flag.to_s] ).to be false
    end
  end

  # Application tokens authenticate as the shared User;-1, which must never be bucketed.
  describe "a caller with an application JWT" do
    let( :app_headers ) do
      { "HTTP_AUTHORIZATION" => JsonWebToken.applicationToken }
    end

    it "is treated as anonymous, not as actor User;-1" do
      Flipper.enable_actor( flag, User.new( id: -1, login: "anonymous" ) )
      get "/feature_flags", headers: app_headers
      expect( response.response_code ).to eq 200
      expect( body["flags"][flag.to_s] ).to be false
    end

    it "is not swept into a percentage rollout" do
      Flipper.enable_percentage_of_actors( flag, 100 )
      get "/feature_flags", headers: app_headers
      expect( body["flags"][flag.to_s] ).to be false
    end

    it "is never enrolled in an experiment" do
      Flipper.enable( FeatureFlagging.experiment_flag( :hello_world ) )
      get "/feature_flags", headers: app_headers
      expect( body["experiments"]["hello_world"] ).to be_nil
    end
  end

  # WEB-1434 scenario 2: the app sends ?locale=<app language>; Node forwards query params.
  describe "a caller targeted by locale" do
    before { Flipper.enable_group( flag, :locale_en ) }

    it "resolves locale_en from the locale param while logged out" do
      get "/feature_flags", params: { locale: "en-GB" }
      expect( body["flags"][flag.to_s] ).to be true
      get "/feature_flags", params: { locale: "fr" }
      expect( body["flags"][flag.to_s] ).to be false
    end

    it "resolves locale_en for a logged-out app with an application JWT" do
      headers = { "HTTP_AUTHORIZATION" => JsonWebToken.applicationToken }
      get "/feature_flags", params: { locale: "fr" }, headers: headers
      expect( body["flags"][flag.to_s] ).to be false
      get "/feature_flags", params: { locale: "en" }, headers: headers
      expect( body["flags"][flag.to_s] ).to be true
    end

    it "prefers the locale param over a signed-in user's saved locale" do
      user = User.make!( locale: "en" )
      get "/feature_flags", params: { locale: "fr" },
        headers: { "HTTP_AUTHORIZATION" => JsonWebToken.encode( user_id: user.id ) }
      expect( body["flags"][flag.to_s] ).to be false
    end

    it "falls back to a signed-in user's saved locale" do
      user = User.make!( locale: "es" )
      get "/feature_flags", headers: { "HTTP_AUTHORIZATION" => JsonWebToken.encode( user_id: user.id ) }
      expect( body["flags"][flag.to_s] ).to be false
    end

    it "keeps the response shape" do
      get "/feature_flags", params: { locale: "en" }
      expect( body.keys ).to match_array %w(flags experiments)
    end
  end

  # The app sends X-Installation-ID on every request, logged in or not; Node forwards it.
  describe "a caller with an installation id" do
    let( :installation_id ) { SecureRandom.uuid }
    let( :install_flag ) { "client_smoke_test_by_install" }
    let( :install_headers ) { { "HTTP_X_INSTALLATION_ID" => installation_id } }

    before { add_install_test_flags }

    it "lists installation-targeted keys like any other" do
      get "/feature_flags", headers: install_headers
      expect( body["flags"].keys ).to match_array [flag.to_s, install_flag]
      expect( body["experiments"].keys ).to match_array %w(hello_world hello_world_by_install)
    end

    it "is bucketed for installation-targeted flags while logged out" do
      Flipper.enable_percentage_of_actors( install_flag, 100 )
      Flipper.enable_percentage_of_actors( flag, 100 )
      get "/feature_flags", headers: install_headers
      expect( body["flags"][install_flag] ).to be true
      expect( body["flags"][flag.to_s] ).to be false
    end

    it "is bucketed with an application JWT too" do
      Flipper.enable_percentage_of_actors( install_flag, 100 )
      get "/feature_flags", headers: install_headers.merge( "HTTP_AUTHORIZATION" => JsonWebToken.applicationToken )
      expect( body["flags"][install_flag] ).to be true
    end

    it "keeps its variant through login" do
      Flipper.enable( :exp_hello_world_by_install )
      user = User.make!
      variants = [
        {},
        { "HTTP_AUTHORIZATION" => JsonWebToken.applicationToken },
        { "HTTP_AUTHORIZATION" => JsonWebToken.encode( user_id: user.id ) }
      ].map do | auth |
        get "/feature_flags", headers: install_headers.merge( auth )
        body["experiments"]["hello_world_by_install"]
      end
      expect( variants.first ).to be_in %w(control treatment)
      expect( variants.uniq.size ).to eq 1
    end

    it "ignores a header that is not a uuid" do
      Flipper.enable_percentage_of_actors( install_flag, 100 )
      get "/feature_flags", headers: { "HTTP_X_INSTALLATION_ID" => "installation123" }
      expect( body["flags"][install_flag] ).to be false
    end
  end
end
