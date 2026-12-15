# frozen_string_literal: true

require "spec_helper"

describe "the admin feature flag readout", type: :request do
  include Devise::Test::IntegrationHelpers

  let( :admin ) { make_admin }
  let( :path ) { "/admin/feature_flags" }
  let( :flipper_path ) { "/admin/feature_flags/flipper" }

  before do
    sign_in admin
    add_test_flags
  end

  it "renders in the admin layout" do
    get path
    expect( response.response_code ).to eq 200
    expect( response.body ).to include "nav-sidebar"
  end

  it "links to the Flipper UI" do
    get path
    expect( response.body ).to include %(href="#{flipper_path}")
  end

  it "is linked from the admin sidebar" do
    get "/admin"
    expect( response.body ).to include %(href="#{path}")
  end

  it "no longer renders the readout on the admin index" do
    get "/admin"
    expect( response.body ).not_to include "client_smoke_test"
  end

  it "reports the pilot flag as off by default" do
    get path
    expect( response.body ).to match( %r{<code>client_smoke_test</code>.*<strong>false</strong>}m )
  end

  it "reports the pilot flag as on once enabled for the admin" do
    Flipper.enable_actor( :client_smoke_test, admin )
    get path
    expect( response.body ).to match( %r{<code>client_smoke_test</code>.*<strong>true</strong>}m )
  end

  it "reflects a percentage rollout without a restart" do
    Flipper.enable_percentage_of_actors( :client_smoke_test, 100 )
    get path
    expect( response.body ).to match( %r{<code>client_smoke_test</code>.*<strong>true</strong>}m )
  end

  it "lists a server-only flag" do
    get path
    expect( response.body ).to include "<code>server_smoke_test</code>"
    expect( response.body ).to include I18n.t( :feature_flags_kind_server )
  end

  it "lists a flag created at runtime" do
    Flipper.add( :client_brand_new )
    get path
    expect( response.body ).to include "<code>client_brand_new</code>"
  end

  it "shows the experiment under its bare name" do
    get path
    expect( response.body ).to include I18n.t( :feature_flags_your_variant, experiment: "hello_world" )
  end

  it "shows the admin as unenrolled in the experiment by default" do
    get path
    expect( response.body ).to include I18n.t( :feature_flags_not_enrolled )
  end

  it "shows an assigned variant once the experiment flag is on" do
    Flipper.enable( :exp_hello_world )
    get path
    expect( response.body ).not_to include I18n.t( :feature_flags_not_enrolled )
    expect( response.body ).to match( %r{<strong>(control|treatment)</strong>} )
  end

  describe "the installation preview" do
    let( :installation_id ) { SecureRandom.uuid }
    let( :label ) { I18n.t( :feature_flags_for_installation ) }

    before { add_install_test_flags }

    it "offers an installation id field" do
      get path
      expect( response.body ).to include %(name="installation_id")
    end

    it "offers a clear button that drops the entered id" do
      get path, params: { installation_id: installation_id }
      expect( response.body ).to match( %r{<a[^>]*href="#{path}"[^>]*>#{I18n.t( :feature_flags_clear )}</a>} )
    end

    it "marks installation-targeted flags" do
      get path
      row = Nokogiri::HTML( response.body ).at_css( "tr[id='client_smoke_test_by_install']" )
      expect( row.at_css( "select[name='bucket_by'] option[selected]" )["value"] ).to eq "installation"
    end

    it "shows nothing for an installation until one is entered" do
      get path
      expect( response.body ).not_to include I18n.t( :feature_flags_for_installation )
    end

    it "shows an installation's percentage result" do
      Flipper.enable_percentage_of_actors( :client_smoke_test_by_install, 100 )
      get path, params: { installation_id: installation_id }
      expect( response.body ).to include I18n.t( :feature_flags_for_installation )
      expect( response.body ).to match(
        %r{<code>client_smoke_test_by_install</code>.*#{label}\s*<strong>true</strong>}m
      )
    end

    it "shows the installation's variant, matching the endpoint" do
      Flipper.enable( :exp_hello_world_by_install )
      expected = FeatureFlagging.variant( :hello_world_by_install, nil, installation_id: installation_id )
      get path, params: { installation_id: installation_id }
      expect( response.body ).to match(
        %r{<code>exp_hello_world_by_install</code>.*#{label}\s*<strong>#{expected}</strong>}m
      )
    end

    # Not ?locale=, which would also switch the page's own language.
    it "offers a preview locale field defaulting to the page locale" do
      get path
      expect( response.body ).to match( /<input[^>]*name="preview_locale"[^>]*value="en"/ )
    end

    it "previews both columns in the entered locale without translating the page" do
      Flipper.enable_group( :client_smoke_test_by_install, :locale_en )
      you = Regexp.escape( I18n.t( :feature_flags_enabled_for_you ) )
      install = Regexp.escape( label )
      { "fr" => false, "en-GB" => true }.each do | locale, expected |
        get path, params: { installation_id: installation_id, preview_locale: locale }
        result = "\\s*<strong>#{expected}</strong>"
        expect( response.body ).to match(
          %r{<code>client_smoke_test_by_install</code>.*#{you}#{result}.*#{install}#{result}}m
        ), locale
      end
    end

    it "says when the id is not a uuid" do
      get path, params: { installation_id: "installation123" }
      expect( response.body ).to include I18n.t( :feature_flags_invalid_installation_id )
      expect( response.body ).not_to include I18n.t( :feature_flags_for_installation )
    end
  end

  describe "the targeting form" do
    let( :key ) { "client_smoke_test" }
    let( :row ) { Nokogiri::HTML( response.body ).at_css( "tr[id='#{key}']" ) }

    it "offers account or app installation for client flags and experiments, account by default" do
      get path
      expect( row.at_css( "form" )["action"] ).to eq "#{path}/targeting"
      expect( row.at_css( "input[name='key']" )["value"] ).to eq key
      expect( row.css( "select[name='bucket_by'] option" ).map {| option | option["value"] } ).
        to eq %w(user installation)
      expect( row.at_css( "select[name='bucket_by'] option[selected]" )["value"] ).to eq "user"
      expect( response.body ).to match( /<tr id="exp_hello_world">.*?name="bucket_by"/m )
    end

    it "offers nothing for a server-only flag" do
      get path
      expect( Nokogiri::HTML( response.body ).at_css( "tr[id='server_smoke_test'] form" ) ).to be_nil
    end

    it "is open while the flag has no gate" do
      get path
      expect( row.at_css( "select[name='bucket_by']" )["disabled"] ).to be_nil
      expect( response.body ).not_to include I18n.t( :feature_flags_targeting_locked )
    end

    it "is disabled, with the reason, once the flag has a gate" do
      Flipper.enable_percentage_of_actors( key, 10 )
      get path
      expect( row.at_css( "select[name='bucket_by']" )["disabled"] ).to be_present
      expect( row.at_css( "input[type='submit']" )["disabled"] ).to be_present
      expect( row.text ).to include I18n.t( :feature_flags_targeting_locked )
    end
  end

  describe "setting a flag's targeting" do
    let( :key ) { "client_smoke_test" }
    let( :targeting_path ) { "#{path}/targeting" }

    # The setting references a flipper_features row, which the suite's in-memory Flipper never writes.
    before { Flipper::Adapters::ActiveRecord::Feature.create!( key: key ) }

    it "saves app installation targeting and who chose it, then returns to the flag's row" do
      patch targeting_path, params: { key: key, bucket_by: "installation" }
      setting = FeatureFlagSetting.find_by( feature_key: key )
      expect( setting.bucket_by ).to eq "installation"
      expect( setting.user ).to eq admin
      expect( response ).to redirect_to "#{path}##{key}"
      expect( FeatureFlagging.bucket_by( key ) ).to eq :installation
    end

    it "changes an existing setting" do
      FeatureFlagSetting.create!( feature_key: key, bucket_by: "installation" )
      patch targeting_path, params: { key: key, bucket_by: "user" }
      expect( FeatureFlagSetting.where( feature_key: key ).pluck( :bucket_by ) ).to eq %w(user)
      expect( FeatureFlagging.bucket_by( key ) ).to eq :user
    end

    it "confirms the change" do
      patch targeting_path, params: { key: key, bucket_by: "installation" }
      follow_redirect!
      expect( response.body ).to include I18n.t( :feature_flags_targeting_saved )
    end

    # Changing it later would move everyone to a new percentage bucket and variant.
    it "refuses once the flag has a gate" do
      Flipper.enable_percentage_of_actors( key, 10 )
      patch targeting_path, params: { key: key, bucket_by: "installation" }
      expect( FeatureFlagSetting.where( feature_key: key ) ).not_to exist
      follow_redirect!
      expect( response.body ).to include I18n.t( :feature_flags_targeting_locked )
    end

    it "allows it again once the flag is disabled" do
      Flipper.enable_percentage_of_actors( key, 10 )
      Flipper.disable( key )
      patch targeting_path, params: { key: key, bucket_by: "installation" }
      expect( FeatureFlagging.bucket_by( key ) ).to eq :installation
    end

    it "refuses a server-only flag, a flag that does not exist, and an unknown value" do
      Flipper::Adapters::ActiveRecord::Feature.create!( key: "server_smoke_test" )
      [
        { key: "server_smoke_test", bucket_by: "installation" },
        { key: "client_missing", bucket_by: "installation" },
        { key: key, bucket_by: "device" },
        { bucket_by: "installation" }
      ].each do | params |
        patch targeting_path, params: params
        expect( flash[:error] ).to eq( I18n.t( :feature_flags_targeting_invalid ) ), params.inspect
      end
      expect( FeatureFlagSetting.count ).to eq 0
    end
  end

  it "renders an empty state when no flags exist" do
    Flipper.instance = Flipper.new( Flipper::Adapters::Memory.new )
    get path
    expect( response.body ).to include I18n.t( :feature_flags_none_html, url: flipper_path )
  end
end

# Controller spec: admin_required's throw :abort escapes the integration stack, so it is caught here.
describe Admin::FeatureFlagsController, type: :controller do
  render_views

  it "redirects anonymous visitors" do
    catch( :abort ) { get :index }
    expect( response ).to be_redirect
  end

  it "does not show the flag readout to non-admins" do
    sign_in User.make!
    catch( :abort ) { get :index }
    expect( response ).to be_redirect
    expect( response.body ).not_to include "client_smoke_test"
  end

  it "does not show the flag readout to curators" do
    sign_in make_curator
    catch( :abort ) { get :index }
    expect( response ).to be_redirect
    expect( response.body ).not_to include "client_smoke_test"
  end

  it "does not let non-admins set a flag's targeting" do
    add_test_flags
    Flipper::Adapters::ActiveRecord::Feature.create!( key: "client_smoke_test" )
    [User.make!, make_curator].each do | user |
      sign_in user
      catch( :abort ) { patch :targeting, params: { key: "client_smoke_test", bucket_by: "installation" } }
      expect( response ).to be_redirect
    end
    expect( FeatureFlagSetting.count ).to eq 0
  end

  it "shows the flag readout to admins" do
    sign_in make_admin
    add_test_flags
    get :index
    expect( response.body ).to include "client_smoke_test"
  end
end
