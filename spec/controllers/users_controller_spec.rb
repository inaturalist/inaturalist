# frozen_string_literal: true

require "#{File.dirname( __FILE__ )}/../spec_helper"

describe UsersController, "dashboard" do
  elastic_models( Observation )
  it "should be accessible when signed in" do
    user = User.make!
    sign_in user
    get :dashboard
    expect( response ).to be_successful
  end

  describe "rendering" do
    render_views

    it "is responsive for a user in no test group" do
      user = User.make!
      expect( user.test_groups ).to be_blank
      sign_in user
      get :dashboard
      expect( assigns( :responsive ) ).to be_truthy
      expect( response.body ).to have_tag( "meta[name=viewport][content*='width=device-width']" )
      doc = Nokogiri::HTML( response.body )
      expect( doc.at_css( "h3 .logged-in-user-image" ) ).not_to be_nil
      expect( doc.at_css( "#UserSubnavTabDrawer" ) ).not_to be_nil
      expect( doc.at_css( ".dashboard-columns" ) ).not_to be_nil
    end
  end

  describe "announcements" do
    describe "donation shortcodes" do
      render_views

      let( :shortcode_body ) { '<p class="donate">[donation-label tier="min"]</p>' }

      def stub_geoip_country( country )
        allow( INatAPIService ).to receive( :geoip_lookup ) do
          # User geocoding on the same request also reads ll
          OpenStruct.new_recursive( results: country ? [{ "country" => country, "ll" => [0, 0] }] : nil )
        end
      end

      def expected_label( country )
        DonationShortcodes.new( country, locale: I18n.locale ).label( tier: "min" )
      end

      before { sign_in create( :user ) }

      [["MX", "MX"], ["DE", "DE"], ["an unknown country", nil]].each do | label, country |
        it "renders the label for #{label}" do
          stub_geoip_country( country )
          create :announcement, placement: Announcement::USERS_DASHBOARD_SIDEBAR, body: shortcode_body
          get :dashboard
          expect( Nokogiri::HTML( response.body ).at_css( ".donate" ).text ).to eq expected_label( country )
        end
      end
    end

    it "should target a site" do
      site = create :site
      annc = create :announcement
      annc.sites << site
      user = create :user, site: site
      sign_in user
      get :dashboard, params: { inat_site_id: site.id }
      expect( assigns( :announcements ) ).to include annc
    end

    it "should include an anouncement without a site if one with a site exists" do
      annc = create :announcement
      site = create :site
      site_annc = create :announcement
      site_annc.sites << site
      user = create :user, site: site
      sign_in user
      get :dashboard, params: { inat_site_id: site.id }
      expect( assigns( :announcements ) ).to include site_annc
      expect( assigns( :announcements ) ).to include annc
    end

    # The intent is to allow the creation of a siteless announcement that can
    # be *overridden* for a site, e.g. an announcement to all iNat users that
    # iNatMX chooses to translate into Spanish
    describe "there exists another annc targeting a site that excludes non-site anncs" do
      it "should not include an anouncement without a site" do
        annc = create :announcement
        site = create :site
        site_annc = create :announcement, excludes_non_site: true
        site_annc.sites << site
        user = create :user, site: site
        sign_in user
        get :dashboard, params: { inat_site_id: site.id }
        expect( assigns( :announcements ) ).to include site_annc
        expect( assigns( :announcements ) ).not_to include annc
      end
    end

    it "should target locales within a family" do
      a = Announcement.make!
      locale_a = Announcement.make!( locales: ["es"], parent_announcement_id: a.id )
      u = User.make!( locale: "es" )
      sign_in u
      get :dashboard, params: { locale: "es" }
      expect( assigns( :announcements ) ).to include locale_a
      expect( assigns( :announcements ) ).not_to include a
    end

    it "should appear for everyone without targeting" do
      a = Announcement.make!
      sign_in User.make!
      get :dashboard
      expect( assigns( :announcements ) ).to include a
    end

    it "should appear for everyone without targeting even if the user has a site and a locale" do
      a = Announcement.make!
      site = Site.make!
      sign_in User.make!( locale: "es", site: site )
      get :dashboard, params: { inat_site_id: site.id }
      expect( assigns( :announcements ) ).to include a
    end

    describe "rendering" do
      render_views

      describe "for regular users" do
        let( :user ) { create :user }
        before { sign_in user }

        it "should not include dismissed" do
          a = create :announcement, dismissible: true
          a.dismiss_user_ids << user.id
          a.save!
          expect( a ).to be_dismissed_by user
          get :dashboard
          expect( response.body ).not_to include a.body
        end

        it "should not be shown if targeting staff" do
          a = create :announcement, prefers_target_staff: true
          get :dashboard
          expect( response.body ).not_to include a.body
        end

        it "should create an AnnouncementImpression" do
          a = create :announcement
          expect( AnnouncementImpression.where( announcement_id: a.id ).count ).to eq 0
          get :dashboard
          expect( response.body ).to include a.body
          expect( AnnouncementImpression.where( announcement_id: a.id ).count ).to eq 1
        end
      end

      it "should target staff" do
        user = create :user, :as_admin
        sign_in user
        a = create :announcement, prefers_target_staff: true
        get :dashboard
        expect( response.body ).to include a.body
      end

      it "should exclude donorbox monthly supporters" do
        user = create :user,
          donorbox_donor_id: 1,
          donorbox_plan_status: "active",
          donorbox_plan_type: "monthly"
        expect( user ).to be_monthly_donor
        sign_in user
        a = create :announcement, target_logged_in: Announcement::YES, prefers_exclude_monthly_supporters: true
        get :dashboard
        expect( response.body ).not_to include a.body
      end

      it "should exclude fundraiseup monthly supporters" do
        user = create :user,
          virtuous_donor_contact_id: 1,
          fundraiseup_plan_status: "active",
          fundraiseup_plan_frequency: "monthly"
        expect( user ).to be_monthly_donor
        sign_in user
        a = create :announcement, target_logged_in: Announcement::YES, prefers_exclude_monthly_supporters: true
        get :dashboard
        expect( response.body ).not_to include a.body
      end

      describe "priority sidebar placement" do
        let( :user ) { create :user }
        let!( :priority ) { create :announcement, placement: Announcement::USERS_DASHBOARD_PRIORITY_SIDEBAR }
        let!( :sidebar ) { create :announcement, placement: Announcement::USERS_DASHBOARD_SIDEBAR }
        let( :doc ) { Nokogiri::HTML( response.body ) }
        let( :priority_selector ) { "#announcement-#{priority.id}" }

        before { sign_in user }

        def precedes?( first, second )
          ( first <=> second ) == -1
        end

        it "renders above the header for mobile and in the sidebar for desktop" do
          get :dashboard
          mobile = doc.at_css( ".dashboard-priority-mobile #{priority_selector}" )
          expect( mobile ).not_to be_nil
          expect( precedes?( mobile, doc.at_css( ".dashboard-columns" ) ) ).to be true
          expect( doc.at_css( ".dashboard-sidebar .dashboard-priority-sidebar.desktop-only #{priority_selector}" ) ).
            not_to be_nil
          expect( AnnouncementImpression.where( announcement_id: priority.id ).sum( :impressions_count ) ).to eq 1
        end

        it "only renders in the sidebar when there is a users/dashboard announcement" do
          create :announcement, placement: Announcement::USERS_DASHBOARD
          get :dashboard
          expect( doc.at_css( ".dashboard-priority-mobile" ) ).to be_nil
          expect( doc.css( priority_selector ).size ).to eq 1
          sidebar_copy = doc.at_css( ".dashboard-sidebar .dashboard-priority-sidebar #{priority_selector}" )
          expect( sidebar_copy ).not_to be_nil
          expect( doc.at_css( ".dashboard-priority-sidebar.desktop-only" ) ).to be_nil
          expect( precedes?( sidebar_copy, doc.at_css( "#announcement-#{sidebar.id}" ) ) ).to be true
        end
      end
    end
  end
end

describe UsersController, "dashboard_updates" do
  let( :user ) { User.make! }

  before { sign_in user }

  it "ignores the from param and paginates by page" do
    expect_any_instance_of( User ).to receive( :recent_notifications ).
      with( hash_including( filters: [], page: 2 ) ).
      and_return( WillPaginate::Collection.new( 2, 50, 0 ) )
    get :dashboard_updates, params: { from: 1.day.ago.to_i, page: 2 }
    expect( response ).to be_successful
  end
end

describe UsersController, "notifications" do
  let( :user ) { User.make! }

  it "requires login" do
    get :notifications
    expect( response ).to redirect_to( new_user_session_path )
  end

  context "with the notifications_page flag off" do
    render_views
    before { sign_in user }

    it "404s the page" do
      get :notifications
      expect( response ).to have_http_status( :not_found )
    end

    it "404s marking as read without marking anything" do
      expect( UpdateAction ).not_to receive( :user_viewed_updates )
      post :mark_notifications_read
      expect( response ).to have_http_status( :not_found )
    end

    it "links the header menu to the dashboard" do
      get :new_updates
      expect( response.body ).to include( I18n.t( :view_your_dashboard ) )
      expect( response.body ).not_to include( notifications_path )
    end

    it "leaves the link off the dashboard" do
      get :dashboard
      expect( response.body ).not_to include( notifications_path )
    end
  end

  context "signed in with the notifications_page flag on" do
    before do
      Flipper.enable_actor( :notifications_page, user )
      sign_in user
    end

    describe "links" do
      render_views

      it "links to the page from the header menu" do
        get :new_updates
        expect( response.body ).to include( notifications_path )
        expect( response.body ).not_to include( I18n.t( :view_your_dashboard ) )
      end

      it "links to the page from the dashboard" do
        get :dashboard
        expect( response.body ).to include( notifications_path )
      end
    end

    describe "layout" do
      render_views

      it "renders outside .bootstrap" do
        get :notifications
        expect( Nokogiri::HTML( response.body ).at_css( ".bootstrap .notifications-page" ) ).to be_nil
        expect( Nokogiri::HTML( response.body ).at_css( "#wrapper .notifications-page" ) ).not_to be_nil
      end
    end

    it "falls back to all for an unknown category" do
      get :notifications, params: { category: "bogus" }
      expect( assigns( :category ) ).to eq "all"
    end

    describe "with notifications" do
      elastic_models( Observation )
      render_views
      before { enable_has_subscribers }
      after { disable_has_subscribers }

      let( :obs ) { Observation.make!( user: user ) }
      let!( :comment ) { without_delay { Comment.make!( parent: obs ) } }
      let!( :identification ) { without_delay { Identification.make!( observation: obs ) } }

      it "passes the category filters and paginates by 25" do
        allow( UpdateAction ).to receive( :elastic_paginate ).and_call_original
        get :notifications, params: { category: "conversations", page: 2 }
        expect( UpdateAction ).to have_received( :elastic_paginate ).with( hash_including(
          filters: array_including( *UpdateAction.notification_category_filters( "conversations", user )[:filters] ),
          per_page: 25,
          page: 2
        ) )
      end

      { "0" => 1, "-3" => 1, "999999" => 400 }.each do | page, clamped |
        it "clamps page #{page} to #{clamped}" do
          allow( UpdateAction ).to receive( :elastic_paginate ).and_call_original
          get :notifications, params: { page: page }
          expect( UpdateAction ).to have_received( :elastic_paginate ).
            with( hash_including( per_page: 25, page: clamped ) )
          expect( response ).to be_successful
        end
      end

      it "purges notifications whose notifier is gone and leaves them out of the list and counts" do
        Comment.where( id: comment.id ).delete_all
        get :notifications
        expect( assigns( :notifications ).map( &:notifier ) ).to eq [identification]
        expect( assigns( :unread_counts ) ).to include( "all" => 1, "conversations" => 0 )
        expect( UpdateAction.where( notifier_type: "Comment", notifier_id: comment.id ) ).not_to exist
      end

      it "renders unread counts and rows without marking them viewed" do
        get :notifications
        expect( assigns( :unread_counts ) ).to include(
          "all" => 2, "conversations" => 1, "my_observations" => 1, "others_observations" => 0, "other" => 0
        )
        expect( response.body ).to include( "notification-row unread" )
        expect( user.recent_notifications( unviewed: true ).total_entries ).to eq 2
      end

      it "marks only the chosen category read and redirects back to it" do
        post :mark_notifications_read, params: { category: "conversations" }
        expect( response ).to redirect_to( notifications_path( category: "conversations" ) )
        unread = user.recent_notifications( unviewed: true ).map( &:notifier )
        expect( unread ).to eq [identification]
      end
    end
  end
end

describe UsersController, "index" do
  elastic_models( Observation )

  it "renders" do
    get :index
    expect( response ).to be_successful
  end

  it "renders when there is no recent activity" do
    get :index
    expect( assigns( :updates ) ).to be_blank
    expect( response ).to be_successful
  end
end

describe UsersController, "followers and following" do
  render_views
  let( :friendship ) { create :friendship }

  { followers: %i[friend user], following: %i[user friend] }.each do | action, ( subject_role, listed_role ) |
    context action.to_s do
      let( :subject_user ) { friendship.public_send( subject_role ) }
      let( :listed_user ) { friendship.public_send( listed_role ) }

      it "renders stacked UserWithIcon cards" do
        sign_in User.make!
        get action, params: { login: subject_user.login }
        expect( assigns( :responsive ) ).to be true
        expect( response.body ).to have_css( "#friendship-users .UserWithIcon .title a", text: listed_user.login )
        expect( response.body ).not_to have_css( "table.table" )
      end
    end
  end
end

describe UsersController, "leaderboard" do
  elastic_models( Observation )

  it "renders" do
    sign_in User.make! # leaderboard requires auth (unlike the public index)
    get :leaderboard
    expect( response ).to be_successful
  end
end

describe UsersController, "update" do
  let( :user ) { User.make! }
  before { sign_in user }

  it "changes updated_at when changing preferred_project_addition_by" do
    expect do
      put :update, params: { id: user.id, user: { preferred_project_addition_by: "none" } }
      user.reload
    end.to change( user, :updated_at )
  end
end

describe UsersController, "delete" do
  let( :user ) { User.make! }
  elastic_models( Observation )

  it "destroys in a delayed job" do
    sign_in user
    delete :destroy, params: { id: user.id, confirmation: user.login, confirmation_code: user.login }
    expect( Delayed::Job.where( "handler LIKE '%sane_destroy%'" ).count ).to eq 1
    expect( Delayed::Job.where( "unique_hash = '{:\"User::sane_destroy\"=>#{user.id}}'" ).
      count ).to eq 1
  end

  it "redirects with the account_deleted=true parameter" do
    sign_in user
    delete :destroy, params: { id: user.id, confirmation: user.login, confirmation_code: user.login }
    expect( response.redirect_url ).to match /account_deleted=true/
  end

  it "should be possible for the user" do
    sign_in user
    without_delay { delete :destroy, params: { id: user.id, confirmation: user.login, confirmation_code: user.login } }
    expect( response ).to be_redirect
    expect( User.find_by_id( user.id ) ).to be_blank
  end

  it "should be impossible for everyone else" do
    nogoodnik = User.make!
    sign_in nogoodnik
    delete :destroy, params: { id: user.id }
    expect( User.find_by_id( user.id ) ).not_to be_blank
  end

  it "redirects to the user details page if destroyed by an admin" do
    controller.request.host = URI.parse( Site.default.url ).host
    admin_user = make_admin( locale: "en" )
    user = User.make!
    sign_in admin_user
    delete :destroy, params: { id: user.id, confirmation: user.login, confirmation_code: user.login }
    expect( flash[:notice] ).to match( "#{user.login} has been removed from iNaturalist" )
    expect( response ).to be_redirect
    expect( response.redirect_url ).to eq user_url( user )
  end
end

describe UsersController, "set_spammer" do
  elastic_models( Observation )

  describe "non-curators" do
    it "cannot access it" do
      post :set_spammer
      expect( response ).to be_redirect
      expect( flash[:alert] ).to eq "You need to sign in or sign up before continuing."
    end
  end

  describe "curators" do
    before( :each ) do
      @curator = make_curator
      UserPrivilege.make!( privilege: UserPrivilege::INTERACTION, user: @curator )
      sign_in( @curator )
      request.env["HTTP_REFERER"] = "/"
    end

    it "can access it" do
      post :set_spammer
      expect( response ).not_to be_redirect
      expect( flash[:alert] ).to be_blank
    end

    it "can set spammer to true" do
      @user = User.make!( spammer: nil )
      post :set_spammer, params: { id: @user.id, spammer: "true" }
      @user.reload
      expect( @user.spammer ).to be true
    end

    describe "when setting to non-spammer" do
      it "removes spam flags" do
        @user = User.make!
        obs = Observation.make!( user: @user )
        @user.update( spammer: true )
        Flag.make!( flaggable: obs, flag: Flag::SPAM )
        expect( @user.spammer ).to be true
        expect( @user.flags_on_spam_content.count ).to eq 1
        post :set_spammer, params: { id: @user.id, spammer: "false" }
        @user.reload
        expect( @user.spammer ).to be false
        expect( @user.flags_on_spam_content.count ).to eq 0
      end

      it "resolves spam flags" do
        o = Observation.make!
        f = Flag.make!( flaggable: o, flag: Flag::SPAM )
        expect( f ).not_to be_resolved
        post :set_spammer, params: { id: o.user_id, spammer: "false" }
        f.reload
        expect( f ).to be_resolved
      end

      it "marks the current user as the resolver" do
        o = Observation.make!
        f = Flag.make!( flaggable: o, flag: Flag::SPAM )
        post :set_spammer, params: { id: o.user_id, spammer: "false" }
        f.reload
        expect( f.resolver ).to eq @curator
      end
    end

    it "does not resolve spam flags when setting to spammer" do
      o = Observation.make!
      f = Flag.make!( flaggable: o, flag: Flag::SPAM )
      expect( f ).not_to be_resolved
      post :set_spammer, params: { id: o.user_id, spammer: "true" }
      f.reload
      expect( f ).not_to be_resolved
    end

    it "sets the user_id of the flag to the current_user" do
      u = User.make!
      post :set_spammer, params: { id: u.id, spammer: "true" }
      u.reload
      expect( u.flags.last.user ).to eq @curator
    end

    it "resolves the spam flag on the user when setting to non-spammer" do
      u = User.make!( spammer: true )
      post :set_spammer, params: { id: u.id, spammer: "true" }
      u.reload
      flag = u.flags.detect {| f | f.flag == Flag::SPAM }
      expect( flag ).not_to be_blank
      post :set_spammer, params: { id: u.id, spammer: "false" }
      flag.reload
      expect( flag ).to be_resolved
    end
  end
end

describe UsersController, "spam" do
  let( :spammer ) { User.make!( spammer: true ) }

  it "should render 403 when the user is a spammer" do
    get :show, params: { id: spammer.id }
    expect( response.response_code ).to eq 403
  end
end

describe UsersController, "update_session" do
  it "should set session attributes" do
    session[:prefers_observations_search_subview] = "list"
    get :update_session, params: { prefers_observations_search_subview: "grid" }
    expect( session[:prefers_observations_search_subview] ).to eq "grid"
  end

  it "should save preferences for logged in users" do
    user = User.make!( prefers_observations_search_subview: "list" )
    expect( user.prefers_observations_search_subview ).to eq "list"
    sign_in( user )
    get :update_session, params: { prefers_observations_search_subview: "grid" }
    user.reload
    expect( user.prefers_observations_search_subview ).to eq "grid"
  end
end

describe UsersController, "merge" do
  let( :normal_user ) { User.make! }
  let( :curator_user ) { make_curator }
  let( :admin_user ) { make_admin }
  let( :keeper_user ) { User.make!( login: "keeper", name: "keeper" ) }
  let( :reject_user ) { User.make!( login: "reject", name: "reject" ) }
  it "should not work for normal users" do
    sign_in normal_user
    after_delayed_job_finishes do
      expect do
        put :merge, params: { id: keeper_user.id, reject_user_id: reject_user.id }
      end.to throw_symbol( :abort )
    end
    expect( User.find_by_id( reject_user.id ) ).not_to be_blank
  end
  it "should not work for curators" do
    sign_in curator_user
    after_delayed_job_finishes do
      expect do
        put :merge, params: { id: keeper_user.id, reject_user_id: reject_user.id }
      end.to throw_symbol( :abort )
    end
    expect( User.find_by_id( reject_user.id ) ).not_to be_blank
  end
  it "should work for site admins" do
    sign_in admin_user
    after_delayed_job_finishes do
      put :merge, params: { id: keeper_user.id, reject_user_id: reject_user.id }
    end
    expect( User.find_by_id( reject_user.id ) ).to be_blank
  end
  describe "reindexing" do
    elastic_models( Project )
    it "should happen for projects the reject created" do
      proj = Project.make!( :collection, user: reject_user )
      es_proj = Project.elastic_search( where: { id: proj.id } ).results.results[0]
      proj_admin_user = User.find_by_id( es_proj.admins.first.user_id )
      expect( proj_admin_user ).to eq reject_user
      sign_in admin_user
      after_delayed_job_finishes do
        put :merge, params: { id: keeper_user.id, reject_user_id: reject_user.id }
      end
      expect( User.find_by_id( reject_user.id ) ).to be_blank
      es_proj = Project.elastic_search( where: { id: proj.id } ).results.results[0]
      proj_admin_user = User.find_by_id( es_proj.admins.first.user_id )
      expect( proj_admin_user ).to eq keeper_user
    end
  end
end

describe UsersController, "add_role" do
  let( :normal_user ) { User.make! }
  before { Role.make!( name: Role::CURATOR ) }
  it "should not work for a curator" do
    curator_user = make_curator
    sign_in curator_user
    put :add_role, params: { id: normal_user.id, role: Role::CURATOR }
    normal_user.reload
    expect( normal_user ).not_to be_is_curator
  end
  it "should work for a site_admin" do
    Site.make! if Site.default.blank?
    site = Site.make!
    sa = SiteAdmin.make!( site: site )
    normal_user.update!( site: site )
    sign_in sa.user
    put :add_role, params: { id: normal_user.id, role: Role::CURATOR }
    normal_user.reload
    expect( normal_user ).to be_is_curator
  end
  it "should set curator_sponsor to current user" do
    admin_user = make_admin
    sign_in admin_user
    put :add_role, params: { id: normal_user.id, role: Role::CURATOR }
    normal_user.reload
    expect( normal_user ).to be_is_curator
    expect( normal_user.curator_sponsor ).to eq admin_user
  end
end

describe UsersController, "remove_role" do
  let( :curator_user ) { make_curator }
  let( :target_curator_user ) { make_curator }
  it "should not work for a curator" do
    sign_in curator_user
    put :remove_role, params: { id: target_curator_user.id, role: Role::CURATOR }
    target_curator_user.reload
    expect( target_curator_user ).to be_is_curator
  end
  it "should work for a site_admin" do
    Site.make! if Site.default.blank?
    site = Site.make!
    sa = SiteAdmin.make!( site: site )
    target_curator_user.update!( site: site )
    sign_in sa.user
    put :remove_role, params: { id: target_curator_user.id, role: Role::CURATOR }
    target_curator_user.reload
    expect( target_curator_user ).not_to be_is_curator
  end
  it "should nilify curator_sponsor" do
    admin_user = make_admin
    sign_in admin_user
    put :remove_role, params: { id: curator_user.id, role: Role::CURATOR }
    updated_curator_user = User.find_by_id( curator_user.id )
    expect( updated_curator_user ).not_to be_is_curator
    expect( updated_curator_user.curator_sponsor ).to be_blank
  end
end

describe UsersController, "show" do
  it "should with a login" do
    u = User.make!
    get :show, params: { id: u.login }
    expect( assigns( :user ) ).to eq u
    expect( response ).to be_successful
  end

  describe "profile text" do
    render_views

    it "should not allow target=_blank" do
      u = create :user,
        spammer: false,
        description: '<a target="_blank" href="https://www.evil.com">foo</a>'
      get :show, params: { id: u.id }
      elt = Nokogiri::HTML( response.body ).at_css( "a[href='https://www.evil.com']" )
      expect( elt[:target] ).to be_nil
    end
  end

  describe "ambassador badge" do
    render_views

    let( :ambassador ) { User.make!( ambassador_since: Date.new( 2026, 8, 15 ) ) }

    def ambassador_text
      Nokogiri::HTML( response.body ).at_css( "#user-subheader .ambassador" )&.text&.squish
    end

    it "shows for logged out viewers" do
      get :show, params: { id: ambassador.login }
      expect( ambassador_text ).to eq "Ambassador since August 2026"
    end

    it "shows for logged in viewers" do
      sign_in User.make!
      get :show, params: { id: ambassador.login }
      expect( ambassador_text ).to eq "Ambassador since August 2026"
    end

    it "does not show for non-ambassadors" do
      get :show, params: { id: User.make!.login }
      expect( ambassador_text ).to be_nil
    end
  end

  it "is responsive" do
    get :show, params: { id: User.make!.login }
    expect( assigns( :responsive ) ).to be_truthy
  end

  describe "responsive layout" do
    render_views

    it "renders the profile header with the subnav drawer" do
      sign_in User.make!
      get :show, params: { id: User.make!.login }
      doc = Nokogiri::HTML( response.body )
      expect( doc.at_css( "meta[name=viewport]" )[:content] ).to include "width=device-width"
      expect( doc.at_css( ".logged-in-user-image" ) ).to be_nil
      expect( doc.at_css( "#UserSubnavTabDrawer" ) ).not_to be_nil
      expect( doc.at_css( ".profile-container h1 .user_image" ) ).not_to be_nil
    end

    it "does not use the Bootstrap grid" do
      viewer = User.make!
      sign_in viewer
      get :show, params: { id: viewer.login }
      doc = Nokogiri::HTML( response.body )
      grid = doc.css( ".profile-container .row, .profile-container [class*='col-']" ).reject do | elt |
        elt.ancestors( ".list-group" ).any? || elt.at_css( ".list-group" )
      end
      expect( grid ).to be_empty
    end
  end
end

describe UsersController, "moderation" do
  let( :subject_user ) do
    user = UserPrivilege.make!( privilege: UserPrivilege::ORGANIZER ).user
    UserPrivilege.make!( privilege: UserPrivilege::INTERACTION, user: user )
    user
  end
  let( :curator ) { make_curator }
  it "should be viewable by curators" do
    sign_in make_curator
    get :moderation, params: { id: subject_user.login }
    expect( response.response_code ).to eq 200
  end
  it "should not be viewable by non-curators" do
    sign_in User.make!
    get :moderation, params: { id: subject_user.login }
    expect( response.response_code ).not_to eq 200
  end
  it "should not be viewable by a curator if it's about the curator" do
    sign_in curator
    get :moderation, params: { id: curator.login }
    expect( response.response_code ).not_to eq 200
  end
  it "should be viewable by an admin if it's about the admin" do
    admin = make_admin
    sign_in admin
    get :moderation, params: { id: admin.login }
    expect( response.response_code ).to eq 200
  end

  describe "rendering" do
    render_views
    before { sign_in curator }
    it "should work with a flag and ModeratorAction" do
      comment = create :comment, user: subject_user
      flag = create :flag, flaggable: comment
      moderator_action = create(
        :moderator_action,
        resource: comment,
        action: ModeratorAction::HIDE,
        user: make_curator
      )
      get :moderation, params: { id: subject_user.login }
      expect( response.response_code ).to eq 200
      expect( assigns( :records ) ).to include flag
      expect( assigns( :records ) ).to include moderator_action
    end
    it "should work with a ModeratorNote" do
      moderator_note = create :moderator_note, subject_user: subject_user
      get :moderation, params: { id: subject_user.login }
      expect( response.response_code ).to eq 200
      expect( assigns( :records ) ).to include moderator_note
    end
    it "displays ModeratorActions even if the moderated resource has since been deleted" do
      observation = Observation.make!
      identification = Identification.make!( observation: observation, user: observation.user )
      action = ModeratorAction.create(
        resource: identification,
        action: ModeratorAction::HIDE,
        user: make_admin,
        reason: Faker::Lorem.sentence
      )
      identification.destroy
      get :moderation, params: { id: observation.user_id }
      expect( response.response_code ).to eq 200
      expect( assigns( :records ) ).to include action
      expect( assigns( :records ).first.resource ).to be_nil
      expect( response.body ).to have_tag(
        "td", text: /Moderator Action.*Identification.*Removed/m
      )
    end

    describe "flags" do
      let( :flagged_comment ) { create :comment, user: subject_user }
      let( :flag ) { create :flag, flaggable: flagged_comment, flag: "insulting other users" }

      it "shows a badge linking to the flag with its comment count" do
        create :comment, parent: flag
        create :comment, parent: flag
        get :moderation, params: { id: subject_user.login }
        expect( response.body ).to have_tag( "a.badge", text: "2", with: { href: flag_path( flag ) } )
      end

      it "does not show a badge when the flag has no comments" do
        flag
        get :moderation, params: { id: subject_user.login }
        expect( response.body ).not_to have_tag( "a.badge" )
      end

      it "shows the resolver and resolution note for resolved flags" do
        resolver = make_curator
        flag.update!( resolved: true, resolver: resolver, comment: "Warned user, hid photos." )
        get :moderation, params: { id: subject_user.login }
        expect( response.body ).to have_tag( ".flag-resolution" ) do
          with_text( /Resolved by/ )
          with_tag( "a", text: resolver.login )
          with_text( /"Warned user, hid photos."/ )
        end
      end

      it "shows only the resolver for resolved flags without a note" do
        resolver = make_curator
        flag.update!( resolved: true, resolver: resolver )
        get :moderation, params: { id: subject_user.login }
        expect( response.body ).to have_tag( ".flag-resolution" ) do
          with_text( /Resolved by/ )
          with_tag( "a", text: resolver.login )
          without_text( /[:"]/ )
        end
      end

      it "does not show a resolution for unresolved flags" do
        flag
        get :moderation, params: { id: subject_user.login }
        expect( response.body ).not_to have_tag( ".flag-resolution" )
        expect( response.body ).not_to include( "Resolved by" )
      end
    end
  end
end

describe UsersController, "join_test" do
  it "does not allow unauthenticated requests" do
    controller.request.host = URI.parse( Site.default.url ).host
    another_user = User.make!
    put :join_test, params: { test: "test-group", id: another_user.id }
    expect( response ).not_to be_successful
    expect( response.response_code ).to eq 302
    expect( response.location ).to eq new_user_session_url
  end

  it "allows logged-in users to join test groups" do
    controller.request.host = URI.parse( Site.default.url ).host
    user = User.make!
    sign_in user
    expect( user.test_groups ).to be_blank
    put :join_test, params: { test: "test-group", id: user.id }
    expect( response ).to be_redirect
    user.reload
    expect( user.test_groups ).not_to be_blank
    expect( user.test_groups ).to include( "test-group" )
  end

  it "does not allow non-admins to join admin test groups" do
    controller.request.host = URI.parse( Site.default.url ).host
    user = User.make!
    sign_in user
    expect( user.test_groups ).to be_blank
    expect do
      put :join_test, params: { test: User::ADMIN_ONLY_TEST_GROUPS.first, id: user.id }
    end.to throw_symbol( :abort )
    expect( flash[:error] ).to eq "Only administrators may access that page"
    expect( user.test_groups ).to be_blank
  end

  it "allows admins to join admin test groups" do
    controller.request.host = URI.parse( Site.default.url ).host
    user = make_admin
    sign_in user
    expect( user.test_groups ).to be_blank
    put :join_test, params: { test: User::ADMIN_ONLY_TEST_GROUPS.first, id: user.id }
    expect( response ).to be_redirect
    user.reload
    expect( user.test_groups ).not_to be_blank
    expect( user.test_groups ).to include( User::ADMIN_ONLY_TEST_GROUPS.first )
  end

  it "does not allow unpermitted users to join the helpful IDs test group" do
    controller.request.host = URI.parse( Site.default.url ).host
    user = User.make!
    sign_in user
    expect( user.test_groups ).to be_blank
    put :join_test, params: { test: User::HELPFUL_ID_TIPS_TEST_GROUP, id: user.id }
    user.reload
    expect( user.test_groups ).to be_blank
  end

  it "allows permitted users to join the helpful IDs test group" do
    controller.request.host = URI.parse( Site.default.url ).host
    user = User.make!
    user.update_columns( test_groups: User::HELPFUL_ID_TIPS_REVIEWER_TEST_GROUP )
    sign_in user
    expect( user.test_groups ).to include( User::HELPFUL_ID_TIPS_REVIEWER_TEST_GROUP )
    put :join_test, params: { test: User::HELPFUL_ID_TIPS_TEST_GROUP, id: user.id }
    user.reload
    expect( user.test_groups ).to include( User::HELPFUL_ID_TIPS_TEST_GROUP )
  end
end

describe UsersController, "suspend" do
  let( :curator ) { make_curator }
  let( :user_with_expired_suspension ) do
    user = User.make!
    user.update_columns( suspended_at: 2.days.ago, suspended_until: 1.day.ago )
    user
  end

  before do
    sign_in curator
    request.env["HTTP_REFERER"] = "/"
  end

  it "unsuspends a user whose timed suspension has expired" do
    expect( user_with_expired_suspension.suspended_at ).not_to be_nil
    get :suspend, params: { id: user_with_expired_suspension.id }
    user_with_expired_suspension.reload
    expect( user_with_expired_suspension ).not_to be_suspended
  end
end

describe UsersController, "unsuspend" do
  let( :curator ) { make_curator }
  let( :suspended_user ) do
    user = User.make!
    user.update_columns( suspended_at: 1.day.ago, suspended_until: 1.day.from_now )
    user
  end

  before do
    sign_in curator
    request.env["HTTP_REFERER"] = "/"
  end

  it "sets suspended_at to nil" do
    expect( suspended_user.suspended_at ).not_to be_nil
    ModeratorAction.create!(
      resource: suspended_user,
      user: curator,
      action: ModeratorAction::UNSUSPEND,
      reason: "Unsuspending this user"
    )
    suspended_user.reload
    expect( suspended_user.suspended_at ).to be_nil
  end

  it "sets suspended_until to nil" do
    expect( suspended_user.suspended_until ).not_to be_nil
    ModeratorAction.create!(
      resource: suspended_user,
      user: curator,
      action: ModeratorAction::UNSUSPEND,
      reason: "Unsuspending this user"
    )
    suspended_user.reload
    expect( suspended_user.suspended_until ).to be_nil
  end
end
