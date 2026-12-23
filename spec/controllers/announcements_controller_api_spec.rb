# frozen_string_literal: true

require "spec_helper"

describe AnnouncementsController do
  describe "active" do
    describe "response" do
      let( :announcement ) do
        create :announcement,
          placement: Announcement::MOBILE_HOME,
          start: Time.zone.now,
          end: 1.day.from_now,
          body: "Test announcement",
          locales: ["en"],
          dismissible: true,
          clients: [Announcement::CLIENTS[Announcement::MOBILE_HOME].first]
      end

      let( :response_json ) do
        get :active, format: :json
        response.parsed_body
      end

      before do
        announcement
      end

      it "includes placement" do
        expect( response_json.first["placement"] ).to eq( announcement.placement )
      end

      it "includes id" do
        expect( response_json.first["id"] ).to eq( announcement.id )
      end

      it "includes start" do
        expect( response_json.first["start"] ).to eq( announcement.start.as_json )
      end

      it "includes end" do
        expect( response_json.first["end"] ).to eq( announcement.end.as_json )
      end

      it "includes body" do
        expect( response_json.first["body"] ).to eq( announcement.body )
      end

      it "includes locales" do
        expect( response_json.first["locales"] ).to eq( announcement.locales )
      end

      it "includes dismissible" do
        expect( response_json.first["dismissible"] ).to eq( announcement.dismissible )
      end

      it "includes clients" do
        expect( response_json.first["clients"] ).to eq( announcement.clients )
      end
    end

    describe "body_for_mobile" do
      it "wraps body in a full HTML document with FRU script when prefers_embed_fru" do
        fru_announcement = create :announcement, prefers_embed_fru: true, body: "<p>Donate now</p>"
        get :active, format: :json
        json = response.parsed_body.find {| a | a["id"] == fru_announcement.id }
        expect( json["id"] ).to eq( fru_announcement.id )
        expect( json["body"] ).to include( fru_announcement.body )
        expect( json["body"] ).to include( "<!DOCTYPE html>" )
        expect( json["body"] ).to include( "FundraiseUp" )
      end

      it "returns raw body when not prefers_embed_fru" do
        standard_announcement = create :announcement, body: "<p>Hello</p>"
        get :active, format: :json
        json = response.parsed_body.find {| a | a["id"] == standard_announcement.id }
        expect( json["id"] ).to eq( standard_announcement.id )
        expect( json["body"] ).to eq( standard_announcement.body )
      end
    end

    describe "donation shortcodes" do
      let( :shortcode_body ) { '<p class="donate">[donation-label tier="min"]</p>' }

      def stub_geoip_country( country )
        allow( INatAPIService ).to receive( :geoip_lookup ) do
          OpenStruct.new_recursive( results: country ? [{ "country" => country }] : nil )
        end
      end

      def expected_label( country )
        DonationShortcodes.new( country, locale: I18n.locale ).label( tier: "min" )
      end

      before do
        create :announcement,
          placement: Announcement::MOBILE_HOME,
          start: Time.zone.now,
          end: 1.day.from_now,
          body: shortcode_body,
          clients: [Announcement::CLIENTS[Announcement::MOBILE_HOME].first]
      end

      [["MX", "MX"], ["DE", "DE"], ["an unknown country", nil]].each do | label, country |
        it "localizes the body for #{label}" do
          stub_geoip_country( country )
          request.env["HTTP_X_FORWARDED_FOR"] = "1.2.3.4, 10.0.0.1"
          get :active, format: :json
          expect( INatAPIService ).to have_received( :geoip_lookup ).with( hash_including( ip: "1.2.3.4" ), anything )
          expect( response.parsed_body.first["body"] ).to eq(
            "<p class=\"donate\">#{ERB::Util.html_escape( expected_label( country ) )}</p>"
          )
        end
      end
    end

    describe "basic filters" do
      it "only returns announcements that are active" do
        _inactive_announcement = create :announcement, start: 1.day.from_now, end: 2.days.from_now
        active_announcement = create :announcement, start: 1.day.ago, end: 1.day.from_now
        get :active, format: :json
        expect( response.parsed_body.map {| a | a["id"] } ).to eq( [active_announcement.id] )
      end

      it "only returns announcements for the given placement" do
        _other_announcement = create :announcement, placement: Announcement::USERS_DASHBOARD
        mobile_home_announcement = create :announcement, placement: Announcement::MOBILE_HOME
        get :active, format: :json, params: { placement: Announcement::MOBILE_HOME }
        expect( response.parsed_body.map {| a | a["id"] } ).to eq( [mobile_home_announcement.id] )
      end

      it "only returns announcements for the given locale" do
        _other_announcement = create :announcement, locales: ["en"]
        spanish_announcement = create :announcement, locales: ["es"]
        get :active, format: :json, params: { locale: "es" }
        expect( response.parsed_body.map {| a | a["id"] } ).to eq( [spanish_announcement.id] )
      end

      it "falls back from regional locales to language locales" do
        _other_announcement = create :announcement, locales: ["en"]
        spanish_announcement = create :announcement, locales: ["es"]
        get :active, format: :json, params: { locale: "es-MX" }
        expect( response.parsed_body.map {| a | a["id"] } ).to eq( [spanish_announcement.id] )
      end

      it "falls back to announcements targeting no locale" do
        create :announcement, locales: ["en"]
        create :announcement, locales: ["es"]
        no_locale_announcement = create :announcement
        get :active, format: :json, params: { locale: "ja" }
        expect( response.parsed_body.map {| a | a["id"] } ).to include( no_locale_announcement.id )
      end

      it "returns both locale-specific and unrelated global announcements" do
        es_announcement = create :announcement, locales: ["es"]
        global_announcement = create :announcement
        get :active, format: :json, params: { locale: "es" }
        annc_ids = response.parsed_body.map {| a | a["id"] }
        expect( annc_ids ).to include( es_announcement.id )
        expect( annc_ids ).to include( global_announcement.id )
      end

      it "deduplicates linked translation variants by locale" do
        parent = create :announcement, locales: ["en"]
        child_es = create :announcement, locales: ["es"], parent_announcement_id: parent.id
        get :active, format: :json, params: { locale: "es" }
        annc_ids = response.parsed_body.map {| a | a["id"] }
        expect( annc_ids ).to include( child_es.id )
        expect( annc_ids ).not_to include( parent.id )
      end

      it "only returns announcements targeting the requested client" do
        announcement = create :announcement,
          placement: Announcement::MOBILE_HOME,
          clients: [Announcement::CLIENTS[Announcement::MOBILE_HOME].first]
        other_client_announcement = create :announcement,
          placement: Announcement::MOBILE_HOME,
          clients: [Announcement::CLIENTS[Announcement::MOBILE_HOME].last]
        no_client_announcement = create :announcement, placement: Announcement::MOBILE_HOME
        get :active, format: :json, params: { client: Announcement::CLIENTS[Announcement::MOBILE_HOME].first }
        annc_ids = response.parsed_body.map {| a | a["id"] }
        expect( annc_ids ).to include( announcement.id )
        expect( annc_ids ).not_to include( other_client_announcement.id )
        expect( annc_ids ).to include( no_client_announcement.id )
      end

      it "only returns announcements targeting the client by User-Agent" do
        request.headers["User-Agent"] = "iNaturalistReactNative"
        announcement = create :announcement,
          placement: Announcement::MOBILE_HOME,
          clients: [Announcement::INATRN]
        other_client_announcement = create :announcement,
          placement: Announcement::MOBILE_HOME,
          clients: [Announcement::INAT_IOS]
        no_client_announcement = create :announcement, placement: Announcement::MOBILE_HOME
        get :active, format: :json
        annc_ids = response.parsed_body.map {| a | a["id"] }
        expect( annc_ids ).to include( announcement.id )
        expect( annc_ids ).not_to include( other_client_announcement.id )
        expect( annc_ids ).to include( no_client_announcement.id )
      end

      it "only returns mobile placements when placement is mobile" do
        _web_announcement = create :announcement, placement: Announcement::USERS_DASHBOARD
        mobile_announcement = create :announcement, placement: Announcement::MOBILE_HOME
        get :active, format: :json, params: { placement: "mobile" }
        expect( response.parsed_body.map {| a | a["id"] } ).to eq( [mobile_announcement.id] )
      end

      it "accepts multiple comma-separated placements" do
        web_announcement = create :announcement, placement: Announcement::USERS_DASHBOARD
        mobile_announcement = create :announcement, placement: Announcement::MOBILE_HOME
        get :active, format: :json, params: {
          placement: [Announcement::USERS_DASHBOARD, Announcement::MOBILE_HOME].join( "," )
        }
        annc_ids = response.parsed_body.map {| a | a["id"] }
        expect( annc_ids ).to include( mobile_announcement.id )
        expect( annc_ids ).to include( web_announcement.id )
      end

      it "accepts mobile among comma-separated placements" do
        web_announcement = create :announcement, placement: Announcement::USERS_DASHBOARD
        other_web_announcement = create :announcement, placement: Announcement::WELCOME_INDEX
        mobile_announcement = create :announcement, placement: Announcement::MOBILE_HOME
        get :active, format: :json, params: {
          placement: [Announcement::USERS_DASHBOARD, "mobile"].join( "," )
        }
        annc_ids = response.parsed_body.map {| a | a["id"] }
        expect( annc_ids ).to include( mobile_announcement.id )
        expect( annc_ids ).to include( web_announcement.id )
        expect( annc_ids ).not_to include( other_web_announcement.id )
      end
    end

    describe "for logged out" do
      it "excludes announcents that targed logged in users" do
        logged_out_announcement = create :announcement, target_logged_in: Announcement::NO
        logged_in_announcement = create :announcement, target_logged_in: Announcement::YES
        logged_any_announcement = create :announcement, target_logged_in: Announcement::ANY
        get :active, format: :json
        annc_ids = response.parsed_body.map {| a | a["id"] }
        expect( annc_ids ).to include( logged_out_announcement.id )
        expect( annc_ids ).not_to include( logged_in_announcement.id )
        expect( annc_ids ).to include( logged_any_announcement.id )
      end
    end

    describe "for logged in" do
      it "includes announcents that target logged in users" do
        sign_in create( :user )
        logged_out_announcement = create :announcement, target_logged_in: Announcement::NO
        logged_in_announcement = create :announcement, target_logged_in: Announcement::YES
        logged_any_announcement = create :announcement, target_logged_in: Announcement::ANY
        get :active, format: :json
        annc_ids = response.parsed_body.map {| a | a["id"] }
        expect( annc_ids ).not_to include( logged_out_announcement.id )
        expect( annc_ids ).to include( logged_in_announcement.id )
        expect( annc_ids ).to include( logged_any_announcement.id )
      end

      it "excludes announcements the user has dismissed" do
        user = create( :user )
        dismissed_announcement = create :announcement, dismissible: true, dismiss_user_ids: [user.id]
        active_announcement = create :announcement
        sign_in user
        get :active, format: :json
        annc_ids = response.parsed_body.map {| a | a["id"] }
        expect( annc_ids ).not_to include( dismissed_announcement.id )
        expect( annc_ids ).to include( active_announcement.id )
      end

      it "targets by site affiliation, not by site viewed" do
        create( :site ) unless Site.default
        user_site = create :site
        user = create :user, site: user_site
        user_site_announcement = create :announcement, sites: [user_site]
        other_site = create( :site )
        other_site_announcement = create :announcement, sites: [other_site]
        nosite_announcement = create :announcement
        sign_in user
        get :active, format: :json, params: { inat_site_id: other_site.id }
        annc_ids = response.parsed_body.map {| a | a["id"] }
        expect( annc_ids ).to include( user_site_announcement.id )
        expect( annc_ids ).not_to include( other_site_announcement.id )
        expect( annc_ids ).to include( nosite_announcement.id )
      end

      it "does not allow dismissed site-specific announcements to exclude undismissed non-site ones" do
        create( :site ) unless Site.default
        user_site = create :site
        user = create :user, site: user_site
        site_announcement = create :announcement, sites: [user_site], dismissible: true, dismiss_user_ids: [user.id]
        nosite_announcement = create :announcement
        sign_in user
        get :active, format: :json
        annc_ids = response.parsed_body.map {| a | a["id"] }
        expect( annc_ids ).not_to include( site_announcement.id )
        expect( annc_ids ).to include( nosite_announcement.id )
      end

      it "does not allow dismissed locale-specific announcements to exclude undismissed non-locale ones" do
        user = create :user
        locale_announcement = create :announcement, locales: ["en"], dismissible: true, dismiss_user_ids: [user.id]
        no_locale_announcement = create :announcement
        sign_in user
        get :active, format: :json, params: { locale: "en" }
        annc_ids = response.parsed_body.map {| a | a["id"] }
        expect( annc_ids ).not_to include( locale_announcement.id )
        expect( annc_ids ).to include( no_locale_announcement.id )
      end

      it "targets unconfirmed user" do
        unconfirmed_user = create( :user, confirmed_at: nil )
        unconfirmed_announcement = create :announcement, prefers_target_unconfirmed_users: true
        sign_in unconfirmed_user
        get :active, format: :json
        annc_ids = response.parsed_body.map {| a | a["id"] }
        expect( annc_ids ).to include( unconfirmed_announcement.id )
      end

      it "does not target confirmed users if targeting unconfirmed users" do
        unconfirmed_announcement = create :announcement,
          target_logged_in: Announcement::YES,
          prefers_target_unconfirmed_users: true
        sign_in create( :user )
        get :active, format: :json
        annc_ids = response.parsed_body.map {| a | a["id"] }
        expect( annc_ids ).not_to include( unconfirmed_announcement.id )
      end

      it "includes users by observation oauth application ids" do
        app = create :oauth_application, official: true
        app_obs = create :observation, oauth_application: app
        app_annc = create :announcement,
          target_logged_in: Announcement::YES,
          include_observation_oauth_application_ids: [app.id]
        oth_annc = create :announcement,
          target_logged_in: Announcement::YES,
          include_observation_oauth_application_ids: [OauthApplication::WEB_APP_ID]
        sign_in app_obs.user
        get :active, format: :json
        annc_ids = response.parsed_body.map {| a | a["id"] }
        expect( annc_ids ).to include( app_annc.id )
        expect( annc_ids ).not_to include( oth_annc.id )
      end

      it "excludes users by observation oauth application ids" do
        app = create :oauth_application, official: true
        app_obs = create :observation, oauth_application: app
        app_annc = create :announcement,
          target_logged_in: Announcement::YES,
          exclude_observation_oauth_application_ids: [app.id]
        oth_annc = create :announcement,
          target_logged_in: Announcement::YES,
          exclude_observation_oauth_application_ids: [OauthApplication::WEB_APP_ID]
        sign_in app_obs.user
        get :active, format: :json
        annc_ids = response.parsed_body.map {| a | a["id"] }
        expect( annc_ids ).not_to include( app_annc.id )
        expect( annc_ids ).to include( oth_annc.id )
      end
    end

    it "creates announcement impressions" do
      sign_in create( :user )
      announcement = create :announcement
      expect do
        get :active, format: :json
      end.to change( AnnouncementImpression, :count ).by( 1 )
      expect( AnnouncementImpression.last.announcement ).to eq( announcement )
    end

    describe "with overlapping mobile announcements" do
      let( :user ) { create :user }
      let( :earlier_start ) { 2.days.ago }
      let!( :earlier ) do
        create :announcement, placement: Announcement::MOBILE_HOME, start: earlier_start, dismissible: true
      end
      let!( :later ) { create :announcement, placement: Announcement::MOBILE_HOME, start: 1.day.ago }

      def active_ids( placement = "mobile" )
        get :active, format: :json, params: { placement: placement }
        response.parsed_body.map {| a | a["id"] }
      end

      def impressions_for( announcement )
        AnnouncementImpression.where( announcement: announcement ).sum( :impressions_count )
      end

      it "returns and counts only the earliest for a logged-in user" do
        sign_in user
        expect( active_ids ).to eq( [earlier.id] )
        expect( impressions_for( earlier ) ).to eq( 1 )
        expect( impressions_for( later ) ).to eq( 0 )
      end

      it "returns and counts the next one once the earliest is dismissed" do
        sign_in user
        earlier.update!( dismiss_user_ids: [user.id] )
        expect( active_ids ).to eq( [later.id] )
        expect( impressions_for( later ) ).to eq( 1 )
      end

      it "skips an earlier one that is not targeted to the user" do
        sign_in user
        earlier.update!( target_logged_in: Announcement::NO )
        expect( active_ids ).to eq( [later.id] )
      end

      it "breaks a start tie with the order of Announcement.active" do
        sign_in user
        tied = create :announcement, placement: Announcement::MOBILE_HOME, start: earlier_start
        expect( active_ids ).to eq( [tied.id] )
      end

      it "returns and counts all of them for a logged-out request" do
        expect( active_ids ).to contain_exactly( earlier.id, later.id )
        expect( impressions_for( earlier ) ).to eq( 1 )
        expect( impressions_for( later ) ).to eq( 1 )
      end

      # An application token authenticates as the shared User;-1, which is a
      # logged-out app whose dismissals live on the device.
      it "returns all of them for an application JWT" do
        request.headers["Authorization"] = JsonWebToken.applicationToken
        expect( active_ids ).to contain_exactly( earlier.id, later.id )
      end

      it "returns all of them when the request also asks for a web placement" do
        sign_in user
        expect( active_ids( "#{Announcement::USERS_DASHBOARD},mobile" ) ).to contain_exactly( earlier.id, later.id )
      end
    end

    it "returns every web announcement for a logged-in user" do
      sign_in create( :user )
      announcements = create_list :announcement, 2, placement: Announcement::USERS_DASHBOARD
      get :active, format: :json, params: { placement: Announcement::USERS_DASHBOARD }
      expect( response.parsed_body.map {| a | a["id"] } ).to match_array( announcements.map( &:id ) )
    end
  end

  describe "donation preview" do
    render_views

    let( :admin ) { make_admin }
    let( :shortcode_body ) { '<p class="donate">[donation-label]</p><a href="[donation-url]">give</a>' }
    let( :web_announcement ) { create :announcement, body: shortcode_body }
    let( :mobile_announcement ) do
      create :announcement,
        placement: Announcement::MOBILE_HOME,
        body: shortcode_body,
        clients: [Announcement::CLIENTS[Announcement::MOBILE_HOME].first]
    end

    def expected_label( country, locale: I18n.default_locale )
      ERB::Util.html_escape( DonationShortcodes.new( country, locale: locale ).label )
    end

    before { sign_in admin }

    describe "show with body" do
      def preview_body( params = {} )
        get :show, params: { id: mobile_announcement.id, body: true }.merge( params )
        response.body
      end

      it "renders the default country without a preview country" do
        expect( preview_body ).to include( expected_label( nil ) )
        expect( preview_body ).to include( "currency=USD" )
      end

      it "renders MX amounts for preview_country=MX" do
        body = preview_body( preview_country: "MX" )
        expect( body ).to include( expected_label( "MX" ) )
        expect( body ).to include( "currency=MXN" )
      end

      it "renders DE amounts for preview_country=DE" do
        body = preview_body( preview_country: "DE" )
        expect( body ).to include( expected_label( "DE" ) )
        expect( body ).to include( "currency=EUR" )
      end

      it "renders the default country for an unmapped country" do
        expect( preview_body( preview_country: "ZZ" ) ).to include( "currency=USD" )
      end

      it "accepts a lowercase country code" do
        expect( preview_body( preview_country: "mx" ) ).to include( "currency=MXN" )
      end

      it "ignores a malformed country code" do
        body = preview_body( preview_country: "M<b>X" )
        expect( body ).to include( "currency=USD" )
        expect( body ).not_to include( "M<b>X" )
      end

      it "renders the label and checkout language for preview_locale" do
        body = preview_body( preview_country: "MX", preview_locale: "es-MX" )
        expect( body ).to include( expected_label( "MX", locale: :"es-MX" ) )
        expect( body ).to include( "_lang=es" )
      end

      it "ignores an unsupported preview_locale" do
        body = preview_body( preview_locale: "xx" )
        expect( body ).to include( expected_label( nil ) )
      end

      it "does not change the admin's saved locale" do
        preview_body( preview_locale: "es-MX" )
        expect( admin.reload.locale ).not_to eq "es-MX"
      end
    end

    describe "show" do
      it "renders the preview selectors when the body has donation shortcodes" do
        get :show, params: { id: web_announcement.id }
        expect( response.body ).to include( 'name="preview_country"' )
        expect( response.body ).to include( 'name="preview_locale"' )
      end

      it "does not render the preview selectors without donation shortcodes" do
        announcement = create :announcement, body: "<p>Hello</p>"
        get :show, params: { id: announcement.id }
        expect( response.body ).not_to include( 'name="preview_country"' )
      end

      it "passes the preview params to the mobile preview iframe" do
        get :show, params: { id: mobile_announcement.id, preview_country: "MX", preview_locale: "es-MX" }
        iframe = Nokogiri::HTML( response.body ).at_css( "iframe" )
        expect( iframe["src"] ).to include( "preview_country=MX" )
        expect( iframe["src"] ).to include( "preview_locale=es-MX" )
      end

      it "renders the inline preview in the preview country and locale only" do
        get :show, params: { id: web_announcement.id, preview_country: "MX", preview_locale: "es-MX" }
        expect( response.body ).to include( expected_label( "MX", locale: :"es-MX" ) )
        expect( response.body ).to include( I18n.t( :targeted_variants, locale: :en ) )
      end
    end

    describe "index" do
      it "renders inline previews in the preview country and locale" do
        web_announcement
        get :index, params: { preview_country: "MX", preview_locale: "es-MX" }
        expect( response.body ).to include( expected_label( "MX", locale: :"es-MX" ) )
      end

      it "passes the preview params to mobile preview iframes" do
        mobile_announcement
        get :index, params: { preview_country: "MX", preview_locale: "es-MX" }
        iframe = Nokogiri::HTML( response.body ).at_css( "iframe" )
        expect( iframe["src"] ).to include( "preview_country=MX" )
        expect( iframe["src"] ).to include( "preview_locale=es-MX" )
      end
    end
  end

  describe "donation shortcode help" do
    render_views

    let( :admin ) { make_admin }
    let( :help ) { Nokogiri::HTML( response.body ).at_css( "#donation-shortcode-help" ) }

    before { sign_in admin }

    it "renders on the new form" do
      get :new
      expect( help ).to be_present
      expect( help.text ).to include( "[donation-label" )
      expect( help.text ).to include( "[donation-url" )
    end

    it "renders on the edit form" do
      announcement = create :announcement
      get :edit, params: { id: announcement.id }
      expect( help ).to be_present
    end

    it "lists every attribute the shortcodes accept" do
      get :new
      DonationShortcodes::SHORTCODES.values.flatten.uniq.each do | attribute |
        expect( help.text ).to include( attribute )
      end
    end

    it "shows an example label in the default country" do
      get :new
      expect( help.text ).to include( DonationShortcodes.new( nil ).label )
    end
  end

  describe "load_parent_announcement_options" do
    let( :site ) { create :site }
    let( :user ) { create :user }
    before do
      create( :site ) unless Site.default
      SiteAdmin.create!( site: site, user: user )
      sign_in user
    end

    it "includes announcements from any site" do
      other_site = create :site
      other_site_announcement = create :announcement, sites: [other_site]
      get :new, params: { inat_site_id: site.id }
      option_ids = assigns( :parent_announcement_options ).map( &:last )
      expect( option_ids ).to include( other_site_announcement.id )
    end

    it "excludes child announcements" do
      parent = create :announcement
      child = create :announcement, parent_announcement_id: parent.id
      get :new, params: { inat_site_id: site.id }
      option_ids = assigns( :parent_announcement_options ).map( &:last )
      expect( option_ids ).to include( parent.id )
      expect( option_ids ).not_to include( child.id )
    end

    it "excludes announcements that ended more than 30 days ago" do
      old_announcement = create :announcement, start: 60.days.ago, end: 31.days.ago
      recent_announcement = create :announcement
      get :new, params: { inat_site_id: site.id }
      option_ids = assigns( :parent_announcement_options ).map( &:last )
      expect( option_ids ).to include( recent_announcement.id )
      expect( option_ids ).not_to include( old_announcement.id )
    end

    it "includes current parent even when older than 30 days" do
      old_parent = create :announcement, start: 60.days.ago, end: 31.days.ago
      child = create :announcement, parent_announcement_id: old_parent.id, sites: [site]
      get :edit, params: { id: child.id, inat_site_id: site.id }
      option_ids = assigns( :parent_announcement_options ).map( &:last )
      expect( option_ids ).to include( old_parent.id )
    end
  end

  describe "duplicate" do
    let( :site ) { create :site }
    let( :user ) { create :user }
    before do
      create( :site ) unless Site.default
      SiteAdmin.create!( site: site, user: user )
      sign_in user
    end

    it "pre-selects parent announcement when variant param is present" do
      announcement = create :announcement
      get :duplicate, params: { id: announcement.id, variant: true, inat_site_id: site.id }
      expect( assigns( :announcement ).parent_announcement_id ).to eq( announcement.id )
      option_ids = assigns( :parent_announcement_options ).map( &:last )
      expect( option_ids ).to include( announcement.id )
    end

    it "maintains existing parent_announcement_id for standard duplicate button" do
      parent_announcement = create :announcement
      announcement = create :announcement, parent_announcement_id: parent_announcement.id
      get :duplicate, params: { id: announcement.id, inat_site_id: site.id }
      expect( assigns( :announcement ).parent_announcement_id ).to be parent_announcement.id
    end
  end

  describe "index" do
    describe "as site admin" do
      let( :site ) { create :site }
      let( :other_site ) { create :site }
      let( :user ) { create :user }
      before do
        create( :site ) unless Site.default
        SiteAdmin.create!( site: site, user: user )
        sign_in user
      end

      it "shows announcements targeted to the admin's site" do
        site_announcement = create :announcement, sites: [site]
        get :index, params: { inat_site_id: site.id }
        expect( assigns( :announcements ) ).to include( site_announcement )
      end

      it "excludes global announcements by default" do
        global_announcement = create :announcement
        get :index, params: { inat_site_id: site.id }
        expect( assigns( :announcements ) ).not_to include( global_announcement )
      end

      it "excludes announcements for other sites by default" do
        other_announcement = create :announcement, sites: [other_site]
        get :index, params: { inat_site_id: site.id }
        expect( assigns( :announcements ) ).not_to include( other_announcement )
      end

      it "shows all announcements when site_filter is all" do
        site_announcement = create :announcement, sites: [site]
        other_announcement = create :announcement, sites: [other_site]
        global_announcement = create :announcement
        get :index, params: { inat_site_id: site.id, site_filter: "all" }
        expect( assigns( :announcements ) ).to include( site_announcement )
        expect( assigns( :announcements ) ).to include( other_announcement )
        expect( assigns( :announcements ) ).to include( global_announcement )
      end
    end
  end

  describe "edit" do
    describe "as site admin" do
      let( :site ) { create :site }
      let( :other_site ) { create :site }
      let( :user ) { create :user }
      before do
        create( :site ) unless Site.default
        SiteAdmin.create!( site: site, user: user )
        sign_in user
      end

      it "allows editing announcements targeted to the admin's site" do
        announcement = create :announcement, sites: [site]
        get :edit, params: { id: announcement.id, inat_site_id: site.id }
        expect( response ).to be_successful
      end

      it "denies editing announcements targeted to another site" do
        announcement = create :announcement, sites: [other_site]
        get :edit, params: { id: announcement.id, inat_site_id: site.id }
        expect( response ).to redirect_to( announcement )
        expect( flash[:error] ).to be_present
      end

      it "denies editing global announcements" do
        announcement = create :announcement
        get :edit, params: { id: announcement.id, inat_site_id: site.id }
        expect( response ).to redirect_to( announcement )
      end
    end

    describe "as staff admin" do
      let( :admin ) { make_admin }
      before { sign_in admin }

      it "can edit any announcement" do
        announcement = create :announcement
        get :edit, params: { id: announcement.id }
        expect( response ).to be_successful
      end
    end
  end

  describe "update" do
    describe "as site admin" do
      let( :site ) { create :site }
      let( :other_site ) { create :site }
      let( :user ) { create :user }
      before do
        create( :site ) unless Site.default
        SiteAdmin.create!( site: site, user: user )
        sign_in user
      end

      it "allows updating announcements targeted to the admin's site" do
        announcement = create :announcement, sites: [site]
        put :update, params: { id: announcement.id, inat_site_id: site.id, announcement: { body: "updated" } }
        expect( response ).to redirect_to( announcement )
      end

      it "denies updating announcements targeted to another site" do
        announcement = create :announcement, sites: [other_site]
        put :update, params: { id: announcement.id, inat_site_id: site.id, announcement: { body: "updated" } }
        expect( response ).to redirect_to( announcement )
        expect( flash[:error] ).to be_present
      end
    end
  end

  describe "destroy" do
    describe "as site admin" do
      let( :site ) { create :site }
      let( :other_site ) { create :site }
      let( :user ) { create :user }
      before do
        create( :site ) unless Site.default
        SiteAdmin.create!( site: site, user: user )
        sign_in user
      end

      it "allows destroying announcements targeted to the admin's site" do
        announcement = create :announcement, sites: [site]
        delete :destroy, params: { id: announcement.id, inat_site_id: site.id }
        expect( Announcement.find_by_id( announcement.id ) ).to be_nil
      end

      it "denies destroying announcements targeted to another site" do
        announcement = create :announcement, sites: [other_site]
        delete :destroy, params: { id: announcement.id, inat_site_id: site.id }
        expect( response ).to redirect_to( announcement )
        expect( Announcement.find_by_id( announcement.id ) ).not_to be_nil
      end

      it "denies destroying global announcements" do
        announcement = create :announcement
        delete :destroy, params: { id: announcement.id, inat_site_id: site.id }
        expect( response ).to redirect_to( announcement )
        expect( Announcement.find_by_id( announcement.id ) ).not_to be_nil
      end
    end
  end
end
