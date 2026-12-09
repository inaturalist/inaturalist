# frozen_string_literal: true

require "#{File.dirname( __FILE__ )}/../spec_helper"

shared_examples_for "a PostsController" do
  let( :user ) { make_user_with_privilege( UserPrivilege::INTERACTION ) }

  describe "routes" do
    it "should accept GET requests" do
      project = Project.make!
      expect( get: "/projects/#{project.id}/journal.json" ).to be_routable
    end

    it "should route a post ID with a slug to show" do
      expect( get: "/posts/123-some-title.json" ).to route_to(
        controller: "posts", action: "show", id: "123-some-title", format: "json"
      )
    end
  end

  describe "index" do
    it "should list journal posts for a project" do
      project = Project.make!
      post = Post.make!( parent: project, user: project.user )
      get :index, format: :json, params: { project_id: project.id }
      json = JSON.parse( response.body )
      expect( response.response_code ).to eq 200
      expect( json.detect {| post_json | post_json["id"] == post.id } ).not_to be_blank
    end

    it "should return the rendered body" do
      project = Project.make!
      post = Post.make!( parent: project, user: project.user, body: "foo\n\nbar" )
      get :index, format: :json, params: { project_id: project.id }
      json = JSON.parse( response.body )
      expect( json.detect {| p | p["id"] == post.id }["body"] ).to include "<p>"
    end

    it "should not include disallowed tags like figure" do
      project = Project.make!
      post = Post.make!( parent: project, user: project.user, body: "<figure>foo</figure>" )
      get :index, format: :json, params: { project_id: project.id }
      json = JSON.parse( response.body )
      expect( json.detect {| p | p["id"] == post.id }["body"] ).not_to match( /<figure>/ )
    end
  end

  describe "show" do
    it "should return a published post with user and parent" do
      project = Project.make!
      post = Post.make!( parent: project, user: project.user, body: "foo\n\nbar" )
      get :show, format: :json, params: { id: post.id }
      expect( response.response_code ).to eq 200
      json = JSON.parse( response.body )
      expect( json["id"] ).to eq post.id
      expect( json["user"]["login"] ).to eq post.user.login
      expect( json["parent"]["title"] ).to eq project.title
      expect( json["parent"]["icon_url"] ).to eq project.icon_url
      expect( json["body"] ).to include "<p>"
    end

    it "should return a site post with the site name" do
      site = Site.make!
      post = Post.make!( parent: site )
      get :show, format: :json, params: { id: post.id }
      expect( JSON.parse( response.body )["parent"]["name"] ).to eq site.name
    end

    it "should not include disallowed tags like figure" do
      post = Post.make!( parent: user, user: user, body: "<figure>foo</figure>" )
      get :show, format: :json, params: { id: post.id }
      expect( JSON.parse( response.body )["body"] ).not_to match( /<figure>/ )
    end

    it "should 404 for another user's unpublished post" do
      other_user = User.make!
      post = Post.make!( parent: other_user, user: other_user, published_at: nil )
      get :show, format: :json, params: { id: post.id }
      expect( response.response_code ).to eq 404
    end

    it "should 404 for a nonexistent post" do
      get :show, format: :json, params: { id: 0 }
      expect( response.response_code ).to eq 404
    end
  end

  describe "for_user" do
    it "should include posts by projects the user belongs to" do
      pu = ProjectUser.make!( user: user )
      post = Post.make!( parent: pu.project, user: pu.project.user )
      get :for_user, format: :json
      json = JSON.parse( response.body )
      expect( json.detect {| post_json | post_json["id"].to_i == post.id } ).not_to be_blank
    end
    it "should not include posts by projects the user doesn't belongs to" do
      pu = ProjectUser.make!
      post = Post.make!( parent: pu.project, user: pu.project.user )
      get :for_user, format: :json
      json = JSON.parse( response.body )
      expect( json.detect {| post_json | post_json["id"].to_i == post.id } ).to be_blank
    end
    it "should not include user posts" do
      friendship = Friendship.make!( user: user )
      post = Post.make!( parent: friendship.friend, user: friendship.friend )
      get :for_user, format: :json
      json = JSON.parse( response.body )
      expect( json.detect {| post_json | post_json["id"].to_i == post.id } ).to be_blank
    end
    it "should include project title" do
      pu = ProjectUser.make!( user: user )
      post = Post.make!( parent: pu.project, user: pu.project.user )
      get :for_user, format: :json
      json = JSON.parse( response.body )
      post = json.detect {| p | p["id"] == post.id }
      expect( post["parent"]["title"] ).to eq pu.project.title
    end
    it "should include project icon_url" do
      pu = ProjectUser.make!( user: user )
      post = Post.make!( parent: pu.project, user: pu.project.user )
      get :for_user, format: :json
      json = JSON.parse( response.body )
      expect( json.detect {| p | p["id"] == post.id }["parent"]["icon_url"] ).to eq pu.project.icon_url
    end
    it "should include site name" do
      site = Site.make!
      user.update( site: site )
      post = Post.make!( parent: site )
      get :for_user, format: :json
      json = JSON.parse( response.body )
      json_post = json.detect {| p | p["id"] == post.id }
      expect( json_post["parent"]["name"] ).to eq site.name
    end
    it "should include site icon_url" do
      site = Site.make!
      user.update( site: site )
      post = Post.make!( parent: site )
      get :for_user, format: :json
      json = JSON.parse( response.body )
      json_post = json.detect {| p | p["id"] == post.id }
      expect( json_post["parent"]["icon_url"] ).to eq site.icon_url
    end
    it "should not include disallowed tags like figure" do
      pu = ProjectUser.make!( user: user )
      post = Post.make!( parent: pu.project, user: pu.project.user, body: "<figure>foo</figure>" )
      get :for_user, format: :json
      json = JSON.parse( response.body )
      expect( json.detect {| p | p["id"] == post.id }["body"] ).not_to match /<figure>/
    end
    it "should include site posts for the user's site" do
      s = Site.make!
      user.update( site: s )
      expect( user.site_id ).to eq s.id
      post = Post.make!( parent: s )
      get :for_user, format: :json
      json = JSON.parse( response.body )
      expect( json.detect {| post_json | post_json["id"].to_i == post.id } ).not_to be_blank
    end
    it "should not include duplicate site posts if the user has joined several projects" do
      s = Site.make!
      3.times { ProjectUser.make!( user: user ) }
      user.update( site: s )
      expect( user.site_id ).to eq s.id
      post = Post.make!( parent: s )
      get :for_user, format: :json
      json = JSON.parse( response.body )
      expect( json.select {| p | p["id"] == post.id }.size ).to eq 1
    end
    it "should not include site posts from other sites" do
      s1 = Site.make!
      s2 = Site.make!
      user.update( site: s1 )
      post = Post.make!( parent: s2 )
      get :for_user, format: :json
      json = JSON.parse( response.body )
      expect( json.detect {| post_json | post_json["id"].to_i == post.id } ).to be_blank
    end

    describe "older_than" do
      let( :pu ) { ProjectUser.make!( user: user ) }
      let( :p1 ) { Post.make!( parent: pu.project, user: pu.project.user ) }
      let( :p2 ) { Post.make!( parent: pu.project, user: pu.project.user ) }
      let( :p3 ) { Post.make!( parent: pu.project, user: pu.project.user ) }
      before do
        expect( p1.published_at ).to be < p2.published_at
        expect( p2.published_at ).to be < p3.published_at
      end
      it "should show posts older than the selected post" do
        get :for_user, format: :json, params: { older_than: p2.id }
        json = JSON.parse( response.body )
        expect( json.detect {| p | p["id"] == p1.id } ).not_to be_blank
      end
      it "should not show posts newer than the selected post" do
        get :for_user, format: :json, params: { older_than: p2.id }
        json = JSON.parse( response.body )
        expect( json.detect {| p | p["id"] == p3.id } ).to be_blank
      end
    end
    describe "newer_than" do
      let( :pu ) { ProjectUser.make!( user: user ) }
      let( :p1 ) { Post.make!( parent: pu.project, user: pu.project.user ) }
      let( :p2 ) { Post.make!( parent: pu.project, user: pu.project.user ) }
      let( :p3 ) { Post.make!( parent: pu.project, user: pu.project.user ) }
      before do
        expect( p1.published_at ).to be < p2.published_at
        expect( p2.published_at ).to be < p3.published_at
      end
      it "should show posts newer than the selected post" do
        get :for_user, format: :json, params: { newer_than: p2.id }
        json = JSON.parse( response.body )
        expect( json.detect {| p | p["id"] == p3.id } ).not_to be_blank
      end
      it "should not show posts older than the selected post" do
        get :for_user, format: :json, params: { newer_than: p2.id }
        json = JSON.parse( response.body )
        expect( json.detect {| p | p["id"] == p1.id } ).to be_blank
      end
    end
  end

  describe "Blog V2 fields" do
    let( :site ) { Site.default }
    let( :author ) { User.make! }
    let( :category ) { BlogCategory.make!( site: site, label: "Frogs" ) }
    let( :cover ) do
      PostImage.make!( user: author, width: 2048, height: 1536, caption: "Cap", attribution: "Photo by A", alt: "Alt" )
    end
    let( :blog_post ) do
      Post.make!(
        parent: site,
        user: author,
        cover_image: cover,
        blog_category: category,
        tag_list: "frogs, toads",
        locale: "es",
        mobile_featured_at: 1.day.ago
      )
    end
    let( :plain_post ) { Post.make!( parent: site, user: author ) }

    def json_for( action, post, params = {} )
      params = params.merge( id: post.id ) if action == :show
      get action, format: :json, params: params
      json = JSON.parse( response.body )
      json.is_a?( Array ) ? json.detect {| p | p["id"] == post.id } : json
    end

    %i[index show for_user].each do | action |
      describe action.to_s do
        it "includes the cover image" do
          json = json_for( action, blog_post )["cover_image"]
          expect( json.keys ).to contain_exactly(
            *%w(original_url large_url medium_url small_url width height caption attribution alt)
          )
          %w(original large medium small).each do | style |
            expect( json["#{style}_url"] ).to match %r{\Ahttps?://[^/]+/.*post_images/#{cover.id}/#{style}\.jpg\z}
          end
          expect( json.values_at( *%w(width height caption attribution alt) ) ).
            to eq [2048, 1536, "Cap", "Photo by A", "Alt"]
        end

        it "includes tag_list, category, locale and mobile_featured_at" do
          json = json_for( action, blog_post )
          expect( json["tag_list"] ).to match_array %w(frogs toads)
          expect( json["blog_category"] ).to eq( { "id" => category.id, "slug" => category.slug, "label" => "Frogs" } )
          expect( json["locale"] ).to eq "es"
          expect( Time.parse( json["mobile_featured_at"] ).to_i ).to eq blog_post.mobile_featured_at.to_i
        end

        it "has nil cover and category and no tags when the post has none" do
          json = json_for( action, plain_post )
          expect( json["cover_image"] ).to be_nil
          expect( json["blog_category"] ).to be_nil
          expect( json["tag_list"] ).to eq []
        end

        it "links a site post to its blog page on the site's URL" do
          json = json_for( action, plain_post )
          expect( json["link"] ).to eq "#{site.url.chomp( '/' )}/blog/#{plain_post.to_param}"
        end
      end
    end

    it "links a journal post on the current site's URL" do
      post = Post.make!( parent: author, user: author )
      expect( json_for( :show, post )["link"] ).
        to eq "#{site.url.chomp( '/' )}#{journal_post_path( author.login, post )}"
    end

    it "links a project post on the current site's URL" do
      project = Project.make!
      post = Post.make!( parent: project, user: project.user )
      expect( json_for( :index, post, project_id: project.id )["link"] ).
        to eq "#{site.url.chomp( '/' )}#{project_journal_post_path( project.slug, post )}"
    end

    it "doesn't link to the host the request came in on" do
      post = Post.make!( parent: author, user: author )
      request.host = "internal.example"
      expect( json_for( :show, post )["link"] ).
        to eq "#{site.url.chomp( '/' )}#{journal_post_path( author.login, post )}"
    end

    it "links a post of a site without a URL on the current site's URL" do
      post = Post.make!( parent: Site.make!( url: nil ), user: author )
      expect( json_for( :show, post )["link"] ).
        to eq "#{site.url.chomp( '/' )}/blog/#{post.to_param}"
    end
  end

  describe "query count" do
    def make_blog_post
      author = User.make!
      Post.make!(
        parent: Site.default,
        user: author,
        cover_image: PostImage.make!( user: author, alt: "Alt" ),
        blog_category: BlogCategory.make!,
        tag_list: "frogs, #{author.login}"
      )
    end

    def queries_for( action )
      count = 0
      counter = lambda do | *, payload |
        count += 1 unless payload[:name] == "SCHEMA" || payload[:cached]
      end
      ActiveSupport::Notifications.subscribed( counter, "sql.active_record" ) do
        get action, format: :json, params: { inat_site_id: Site.default.id, per_page: 200 }
      end
      expect( response ).to be_successful
      count
    end

    %i[index for_user].each do | action |
      it "doesn't grow with page size for #{action}" do
        2.times { make_blog_post }
        # The first request warms caches every later request reuses
        queries_for( action )
        small_page = queries_for( action )
        4.times { make_blog_post }
        large_page = queries_for( action )
        expect( JSON.parse( response.body ).size ).to eq 6
        expect( large_page ).to eq small_page
      end
    end
  end

  describe "index with mobile_featured=true" do
    let( :site ) { Site.default }

    def site_post( mobile_featured_at, published_at: 1.day.ago )
      Post.make!( parent: site, mobile_featured_at: mobile_featured_at, published_at: published_at )
    end

    def index_ids( params )
      get :index, format: :json, params: params
      JSON.parse( response.body ).map {| p | p["id"] }
    end

    it "returns only the site's published, non-spam, app-featured posts" do
      featured = site_post( 1.hour.ago )
      site_post( nil )
      site_post( 1.hour.ago, published_at: nil )
      spam = site_post( 1.hour.ago )
      Flag.make!( flaggable: spam, flag: Flag::SPAM )
      # Blog V2 fields only validate on the default site
      other_site_post = Post.make!( parent: Site.make! )
      other_site_post.update_column( :mobile_featured_at, 1.hour.ago )
      expect( index_ids( inat_site_id: site.id, mobile_featured: true ) ).to eq [featured.id]
    end

    it "orders by newest featured, not newest published" do
      featured_first = site_post( 1.hour.ago, published_at: 3.days.ago )
      featured_later = site_post( 2.days.ago, published_at: 1.hour.ago )
      expect( index_ids( inat_site_id: site.id, mobile_featured: true ) ).
        to eq [featured_first.id, featured_later.id]
    end

    it "returns every published post when mobile_featured is false" do
      featured = site_post( 1.hour.ago )
      unfeatured = site_post( nil )
      expect( index_ids( inat_site_id: site.id, mobile_featured: false ) ).
        to include( featured.id, unfeatured.id )
    end

    it "returns nothing for a project journal" do
      project = Project.make!
      Post.make!( parent: project, user: project.user )
      expect( index_ids( project_id: project.id, mobile_featured: true ) ).to eq []
    end
  end
end

describe PostsController, "oauth authentication" do
  elastic_models( Observation )
  let( :token ) do
    double acceptable?: true, accessible?: true, resource_owner_id: user.id, application: OauthApplication.make!
  end
  before do
    request.env["HTTP_AUTHORIZATION"] = "Bearer xxx"
    allow( controller ).to receive( :doorkeeper_token ) { token }
  end
  before { ActionController::Base.allow_forgery_protection = true }
  after { ActionController::Base.allow_forgery_protection = false }
  it_behaves_like "a PostsController"
end

describe PostsController, "without authentication" do
  elastic_models( Observation )
  describe "show" do
    it "should return a published post" do
      user = User.make!
      post = Post.make!( parent: user, user: user )
      get :show, format: :json, params: { id: post.id }
      expect( JSON.parse( response.body )["user"]["login"] ).to eq post.user.login
    end

    it "should 404 for an unpublished post" do
      user = User.make!
      post = Post.make!( parent: user, user: user, published_at: nil )
      get :show, format: :json, params: { id: post.id }
      expect( response.response_code ).to eq 404
    end
  end

  describe "for_user" do
    it "should return site posts" do
      post = Post.make!( parent: Site.default )
      get :for_user, format: :json
      json = JSON.parse( response.body )
      json_post = json.detect {| p | p["id"] == post.id }
      expect( json_post ).not_to be_blank
    end

    it "includes pagination data in headers" do
      5.times { Post.make!( parent: Site.default ) }
      total_entries = Post.count
      get :for_user, format: :json, params: { page: 1, per_page: 2 }
      expect( response.headers["X-Total-Entries"].to_i ).to eq( total_entries )
      expect( response.headers["X-Page"].to_i ).to eq( 1 )
      expect( response.headers["X-Per-Page"].to_i ).to eq( 2 )
      expect( JSON.parse( response.body ).length ).to eq( 2 )
    end

    it "allows a per_page value of up to but not above 200" do
      get :for_user, format: :json, params: { page: 1, per_page: 199 }
      expect( response.headers["X-Per-Page"].to_i ).to eq( 199 )

      get :for_user, format: :json, params: { page: 1, per_page: 200 }
      expect( response.headers["X-Per-Page"].to_i ).to eq( 200 )

      get :for_user, format: :json, params: { page: 1, per_page: 201 }
      expect( response.headers["X-Per-Page"].to_i ).to eq( 200 )
    end

    it "does not allow per_page values below 1" do
      get :for_user, format: :json, params: { page: 1, per_page: 1 }
      expect( response.headers["X-Per-Page"].to_i ).to eq( 1 )

      get :for_user, format: :json, params: { page: 1, per_page: 0 }
      expect( response.headers["X-Per-Page"].to_i ).to eq( 30 )

      get :for_user, format: :json, params: { page: 1, per_page: -1 }
      expect( response.headers["X-Per-Page"].to_i ).to eq( 30 )
    end
  end
end
