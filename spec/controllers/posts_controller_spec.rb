# frozen_string_literal: true

require "#{File.dirname( __FILE__ )}/../spec_helper"

describe PostsController, "spam" do
  let( :spammer_content ) do
    p = Post.make!( parent: User.make! )
    p.user.update( spammer: true )
    p
  end
  let( :flagged_content ) do
    p = Post.make!( parent: User.make! )
    Flag.make!( flaggable: p, flag: Flag::SPAM )
    p
  end

  describe "show" do
    it "should render 403 when the owner is a spammer" do
      get :show, params: { id: spammer_content.id }
      expect( response.response_code ).to eq 403
    end

    it "should render 403 when content is flagged as spam" do
      get :show, params: { id: spammer_content.id }
      expect( response.response_code ).to eq 403
    end
  end

  describe "index" do
    it "should render atom" do
      expect do
        get :index, format: :atom, params: { login: spammer_content.user.login }
      end.not_to raise_error
    end
  end
end

describe PostsController, "site blog index" do
  render_views
  let( :site ) { Site.default }

  [false, true].each do | blog_v2 |
    context( blog_v2 ? "with blog_v2" : "without blog_v2" ) do
      before { Flipper.enable( :blog_v2 ) if blog_v2 }

      def link?( path )
        !Nokogiri::HTML( response.body ).at_css( "a[href='#{path}']" ).nil?
      end

      it "links site admins to new posts and blog category management" do
        sign_in SiteAdmin.make!( site: site ).user
        get :index, params: { inat_site_id: site.id }
        expect( link?( new_site_post_path ) ).to be true
        expect( link?( blog_categories_path ) ).to be true
      end

      it "doesn't link admins of other sites to blog category management" do
        other_site = Site.make!
        sign_in SiteAdmin.make!( site: other_site ).user
        get :index, params: { inat_site_id: other_site.id }
        expect( link?( blog_categories_path ) ).to be false
      end

      it "doesn't link normal users to new posts or blog category management" do
        sign_in User.make!
        get :index, params: { inat_site_id: site.id }
        expect( link?( new_site_post_path ) ).to be false
        expect( link?( blog_categories_path ) ).to be false
      end
    end
  end
end

describe PostsController, "blog index json" do
  let( :site ) { Site.default }
  let( :category ) { BlogCategory.make!( site: site ) }

  def json
    JSON.parse( response.body )
  end

  it "filters by category slug" do
    in_category = Post.make!( parent: site, published_at: 1.hour.ago, blog_category: category )
    Post.make!( parent: site, published_at: 1.hour.ago )
    get :index, format: :json, params: { category: category.slug }
    expect( json.map {| p | p["id"] } ).to eq [in_category.id]
  end

  it "returns every post for the all category" do
    Post.make!( parent: site, published_at: 1.hour.ago, blog_category: category )
    Post.make!( parent: site, published_at: 1.hour.ago )
    get :index, format: :json, params: { category: "all" }
    expect( json.length ).to eq 2
  end

  it "pages with per_page and reports the total" do
    3.times {| i | Post.make!( parent: site, published_at: i.hours.ago ) }
    get :index, format: :json, params: { per_page: 2, page: 2 }
    expect( json.length ).to eq 1
    expect( response.headers["X-Total-Entries"].to_i ).to eq 3
  end

  it "includes the category and cover" do
    post = Post.make!( parent: site, published_at: 1.hour.ago, blog_category: category )
    cover = PostImage.make!( post: post, user: post.user, alt: "A heron" )
    post.update!( cover_image: cover )
    get :index, format: :json
    expect( json[0]["blog_category"] ).to include( "label" => category.label, "slug" => category.slug )
    expect( json[0]["cover_image_url"] ).to be_present
    expect( json[0]["cover_image_alt"] ).to eq "A heron"
  end

  it "includes the post path" do
    post = Post.make!( parent: site, published_at: 1.hour.ago )
    get :index, format: :json
    expect( json[0]["path"] ).to eq site_post_path( post )
  end

  it "omits the body with skip_body" do
    Post.make!( parent: site, published_at: 1.hour.ago, body: "A heron" )
    get :index, format: :json, params: { skip_body: true }
    expect( json[0] ).not_to have_key( "body" )
  end

  it "includes the formatted body by default" do
    Post.make!( parent: site, published_at: 1.hour.ago, body: "A heron" )
    get :index, format: :json
    expect( json[0]["body"] ).to include "A heron"
  end

  it "leaves out excluded posts" do
    kept = Post.make!( parent: site, published_at: 1.hour.ago )
    excluded = 2.times.map {| i | Post.make!( parent: site, published_at: i.minutes.ago ) }
    get :index, format: :json, params: { exclude: excluded.map( &:id ).join( "," ) }
    expect( json.map {| p | p["id"] } ).to eq [kept.id]
    expect( response.headers["X-Total-Entries"].to_i ).to eq 1
  end

  it "sends the site's shareable image separately from the cover" do
    site.update_columns( shareable_image_file_name: "share.jpg" )
    Site.default( refresh: true )
    Post.make!( parent: site, published_at: 1.hour.ago )
    get :index, format: :json
    expect( json[0]["cover_image_url"] ).to be_nil
    expect( json[0]["fallback_image_url"] ).to include "shareable_image"
  end

  it "keeps the fields existing callers read" do
    post = Post.make!( parent: site, published_at: 1.hour.ago )
    get :index, format: :json
    expect( json[0] ).to include( "id" => post.id, "title" => post.title )
    expect( json[0]["published_at"] ).to be_present
    expect( json[0]["user"] ).to include( "id" => post.user.id, "login" => post.user.login )
    expect( json[0]["user"] ).to have_key( "user_icon_url" )
    expect( json[0]["parent"] ).to include( "id" => site.id, "name" => site.name )
  end
end

describe PostsController, "blog index html" do
  render_views
  let( :site ) { Site.default }

  def html
    Nokogiri::HTML( response.body )
  end

  it "renders the blog list shell when blog_v2 is on" do
    Flipper.enable( :blog_v2 )
    post = Post.make!( parent: site, published_at: 1.hour.ago )
    3.times { Post.make!( parent: site, published_at: 1.minute.ago ) }
    get :index
    expect( response ).to render_template( :blog_index )
    expect( html.at_css( "#BlogPostList a.post-card[href$='#{site_post_path( post )}']" ) ).not_to be_nil
    expect( html.at_css( "a[href$='#{archives_site_posts_path}']" ) ).not_to be_nil
  end

  it "ignores the page and category params" do
    Flipper.enable( :blog_v2 )
    category = BlogCategory.make!( site: site )
    3.times {| i | Post.make!( parent: site, published_at: i.minutes.ago ) }
    newest = Post.make!( parent: site, published_at: 1.hour.ago )
    Post.make!( parent: site, published_at: 2.hours.ago, blog_category: category )
    get :index, params: { page: 2, category: category.slug, per_page: 1 }
    expect( assigns( :posts ).first ).to eq newest
    expect( assigns( :posts ).size ).to eq 2
    expect( assigns( :blog_payload )[:perPage] ).to eq PostsController::BLOG_PER_PAGE
  end

  describe "drafts" do
    before do
      Flipper.enable( :blog_v2 )
      Post.make!( parent: site, published_at: 1.hour.ago )
    end

    let( :editor ) { SiteAdmin.make!( site: site ).user }
    let!( :older_draft ) { Post.make!( :draft, parent: site, title: "Older draft", created_at: 2.days.ago ) }
    let!( :newer_draft ) { Post.make!( :draft, parent: site, title: "Newer draft", created_at: 1.day.ago ) }

    def draft_links
      html.css( ".blog-landing__drafts a" ).map {| a | [a.text.strip, a["href"]] }
    end

    it "lists them newest first, linking to their edit pages, for site editors" do
      sign_in editor
      get :index
      expect( draft_links ).to eq [
        ["Newer draft", edit_site_post_path( newer_draft )],
        ["Older draft", edit_site_post_path( older_draft )]
      ]
      created = Time.iso8601( html.at_css( ".blog-landing__drafts time" )["datetime"] )
      expect( created ).to be_within( 1.second ).of( newer_draft.created_at )
    end

    it "puts them above the featured stories" do
      sign_in editor
      get :index
      sections = html.css( ".blog-landing__drafts, .blog-landing__featured" ).map {| s | s["class"] }
      expect( sections ).to eq ["blog-landing__drafts", "blog-landing__featured"]
    end

    it "has no section when there are none" do
      Post.unpublished.destroy_all
      sign_in editor
      get :index
      expect( html.at_css( ".blog-landing__drafts" ) ).to be_nil
    end

    it "hides them from signed-in readers" do
      sign_in User.make!
      get :index
      expect( html.at_css( ".blog-landing__drafts" ) ).to be_nil
      expect( response.body ).not_to include "Newer draft"
    end

    it "hides them when signed out" do
      get :index
      expect( html.at_css( ".blog-landing__drafts" ) ).to be_nil
      expect( response.body ).not_to include "Newer draft"
    end
  end

  describe "featured stories" do
    before { Flipper.enable( :blog_v2 ) }

    let!( :posts ) { 5.times.map {| i | Post.make!( parent: site, published_at: i.hours.ago ) } }

    it "leads with the most recently featured posts" do
      featured = 3.times.map {| i | Post.make!( parent: site, published_at: 1.day.ago + i.hours, featured_at: 1.day.ago + i.hours ) }.sort_by( &:featured_at ).reverse
      get :index
      expect( assigns( :hero ) ).to eq featured.first
      expect( html.at_css( ".blog-landing__featured .post-card--hero" )["href"] ).to eq site_post_path( featured.first )
      expect( assigns( :side_posts ) ).to eq featured.last( 2 )
      expect( html.css( ".blog-landing__side .post-card" ).map {| a | a["href"] } ).
        to eq( featured.last( 2 ).map {| p | site_post_path( p ) } )
    end

    it "leads with the newest posts when none is featured" do
      get :index
      expect( assigns( :hero ) ).to eq posts[0]
      expect( assigns( :side_posts ) ).to eq posts[1..2]
    end

    it "mixes in most recent posts when there aren't enough featured posts" do
      featured = 2.times.map {| i | Post.make!( parent: site, published_at: 1.day.ago + i.hours, featured_at: 1.day.ago + i.hours ) }.sort_by( &:featured_at ).reverse
      get :index
      expect( assigns( :hero ) ).to eq featured.first
      expect( assigns( :side_posts ) ).to eq [featured.last, posts[0]]
    end

    it "leaves the top stories out of recent posts" do
      get :index
      expect( assigns( :posts ) ).to eq posts[3..]
      expect( assigns( :blog_payload )[:exclude] ).to eq posts.first( 3 ).map( &:id ).join( "," )
      expect( assigns( :blog_payload )[:totalEntries] ).to eq 2
    end
  end

  it "links to the archive when every post is a featured story" do
    Flipper.enable( :blog_v2 )
    3.times {| i | Post.make!( parent: site, published_at: i.hours.ago ) }
    get :index
    expect( html.at_css( "#BlogPostList" ) ).to be_nil
    expect( html.at_css( "a[href$='#{archives_site_posts_path}']" ) ).not_to be_nil
  end

  it "says there are no posts instead of listing them" do
    Flipper.enable( :blog_v2 )
    get :index
    expect( html.at_css( ".blog-landing__empty" ).text ).to eq I18n.t( :no_post_yet )
    expect( html.at_css( ".blog-landing__featured" ) ).to be_nil
    expect( html.at_css( "#BlogPostList" ) ).to be_nil
  end

  it "leaves out recent posts when every post is a featured story" do
    Flipper.enable( :blog_v2 )
    3.times { Post.make!( parent: site, published_at: 1.hour.ago ) }
    get :index
    expect( html.at_css( ".blog-landing__featured" ) ).not_to be_nil
    expect( html.at_css( ".blog-landing__empty" ) ).to be_nil
    expect( html.at_css( "#BlogPostList" ) ).to be_nil
  end

  describe "covers" do
    before { Flipper.enable( :blog_v2 ) }

    it "tint the site's shareable image when a post has none" do
      site.update_columns( shareable_image_file_name: "share.jpg" )
      Site.default( refresh: true )
      Post.make!( parent: site, published_at: 1.hour.ago )
      get :index
      expect( html.at_css( ".post-card--hero img" ) ).to be_nil
      expect( html.at_css( ".post-card--hero .post-card__img--empty" )["style"] ).to include "shareable_image"
    end

    it "use the placeholder without a shareable image" do
      Post.make!( parent: site, published_at: 1.hour.ago )
      get :index
      expect( html.at_css( ".post-card--hero .post-card__img--empty" ) ).not_to be_nil
    end
  end

  describe "header" do
    before { Flipper.enable( :blog_v2 ) }

    it "shows the site's blog logo as the heading" do
      site.update_columns( logo_blog_file_name: "logo.svg" )
      Site.default( refresh: true )
      get :index
      expect( html.at_css( "h1 img" )["alt"] ).to eq "#{site.name} Blog"
    end

    it "shows the blog name as text without a blog logo" do
      get :index
      expect( html.at_css( "h1" ).text.strip ).to eq "#{site.name} Blog"
    end

    it "has a search form that goes to the search page" do
      get :index
      form = html.at_css( ".blog-landing__header form.blog-landing-search" )
      expect( form["action"] ).to eq "/blog/search"
      expect( form["method"] ).to eq "get"
      expect( form.at_css( "input[type=search][name=q]" ) ).not_to be_nil
      expect( form.at_css( "label[for=blog-landing-search-input]" ) ).not_to be_nil
    end
  end

  it "links to the newsletter" do
    Flipper.enable( :blog_v2 )
    get :index
    expect( html.at_css( ".blog-newsletter a[href='/pages/newsletter#subscribe']" ) ).not_to be_nil
  end

  it "leaves the newsletter off other sites' blogs" do
    Flipper.enable( :blog_v2 )
    other_site = Site.make!( url: "http://network.example.org" )
    controller.request.host = URI.parse( other_site.url ).host
    get :index
    expect( response ).to render_template( :blog_index )
    expect( html.at_css( ".blog-newsletter" ) ).to be_nil
  end

  it "leaves the body out of the page payload" do
    Flipper.enable( :blog_v2 )
    4.times { Post.make!( parent: site, published_at: 1.hour.ago ) }
    get :index
    expect( assigns( :blog_payload )[:posts].first ).not_to have_key( "body" )
  end

  it "only lists categories with published posts" do
    Flipper.enable( :blog_v2 )
    used = BlogCategory.make!( site: site )
    BlogCategory.make!( site: site )
    Post.make!( parent: site, published_at: 1.hour.ago, blog_category: used )
    get :index
    expect( assigns( :blog_categories ) ).to eq [used]
  end

  it "leaves out categories whose only published posts are spam" do
    Flipper.enable( :blog_v2 )
    spam_only = BlogCategory.make!( site: site )
    spam = Post.make!( parent: site, published_at: 1.hour.ago, blog_category: spam_only )
    Flag.make!( flaggable: spam, flag: Flag::SPAM )
    get :index
    expect( assigns( :blog_categories ) ).not_to include spam_only
  end

  it "keeps the old index when blog_v2 is off" do
    get :index
    expect( response ).to render_template( :index )
    expect( response ).not_to render_template( :blog_index )
  end

  it "keeps the old index for a journal when blog_v2 is on" do
    Flipper.enable( :blog_v2 )
    user = User.make!
    get :index, params: { login: user.login }
    expect( response ).not_to render_template( :blog_index )
  end
end

describe PostsController, "create" do
  let( :site_only_values ) do
    { featured_at: Time.now, mobile_featured_at: Time.now, blog_category_id: BlogCategory.make!.id }
  end
  describe "for user journal" do
    let( :user ) { User.make! }
    before do
      sign_in user
    end
    it "should work for user" do
      expect do
        post :create, params: { post: { title: "Foo", body: "Bar", parent_type: "User", parent_id: user.id } }
      end.to change( Post, :count ).by( 1 )
    end
    it "should not allow a user to post to another user's journal" do
      expect do
        post :create, params: { post: { title: "Foo", body: "Bar", parent_type: "User", parent_id: User.make!.id } }
      end.not_to change( Post, :count )
    end
    %i[featured_at mobile_featured_at blog_category_id].each do | field |
      it "should not save #{field}" do
        expect do
          post :create, params: {
            post: {
              title: "Foo",
              body: "Bar",
              parent_type: "User",
              parent_id: user.id,
              field => site_only_values[field]
            }
          }
        end.not_to change( Post, :count )
      end
    end
  end
  describe "for projects" do
    let( :user ) { make_user_with_privilege( UserPrivilege::ORGANIZER ) }
    before do
      sign_in user
    end
    it "should work for a curator" do
      project = Project.make!( user: user )
      expect( project ).to be_curated_by user
      expect do
        post :create, params: { post: { title: "Foo", body: "Bar", parent_type: "Project", parent_id: project.id } }
      end.to change( Post, :count ).by( 1 )
    end
    it "should not work for a non-curator" do
      project = Project.make!
      expect( project ).not_to be_curated_by user
      expect do
        post :create, params: { post: { title: "Foo", body: "Bar", parent_type: "Project", parent_id: project.id } }
      end.not_to change( Post, :count )
    end
    %i[featured_at mobile_featured_at blog_category_id].each do | field |
      it "should not save #{field}" do
        project = Project.make!( user: user )
        expect do
          post :create, params: {
            post: {
              title: "Foo",
              body: "Bar",
              parent_type: "Project",
              parent_id: project.id,
              field => site_only_values[field]
            }
          }
        end.not_to change( Post, :count )
      end
    end
  end
  describe "for sites" do
    let( :site ) { Site.default }
    it "should work for a site admin" do
      user = SiteAdmin.make!( site: site ).user
      sign_in user
      expect do
        post :create, params: { post: { title: "Foo", body: "Bar", parent_type: "Site", parent_id: site.id } }
      end.to change( Post, :count ).by( 1 )
    end
    it "should not work for a normal user" do
      user = User.make!
      sign_in user
      expect do
        post :create, params: { post: { title: "Foo", body: "Bar", parent_type: "Site", parent_id: site.id } }
      end.not_to change( Post, :count )
    end
    it "should let a site admin set the blog fields" do
      sign_in SiteAdmin.make!( site: site ).user
      category = BlogCategory.make!( site: site )
      post :create, params: {
        post: {
          title: "Foo",
          body: "Bar",
          parent_type: "Site",
          parent_id: site.id,
          featured_at: Time.now,
          mobile_featured_at: Time.now,
          blog_category_id: category.id,
          locale: "fr"
        }
      }
      created = Post.last
      expect( created.featured_at ).not_to be_nil
      expect( created.mobile_featured_at ).not_to be_nil
      expect( created.blog_category ).to eq category
      expect( created.locale ).to eq "fr"
    end
    it "should set the featured timestamps from the form checkboxes" do
      sign_in SiteAdmin.make!( site: site ).user
      post :create, params: {
        post: {
          title: "Foo",
          body: "Bar",
          parent_type: "Site",
          parent_id: site.id,
          featured: "1",
          mobile_featured: "1"
        }
      }
      created = Post.last
      expect( created.featured_at ).not_to be_nil
      expect( created.mobile_featured_at ).not_to be_nil
    end
    it "should save the category and tags from the form" do
      sign_in SiteAdmin.make!( site: site ).user
      category = BlogCategory.make!( site: site )
      post :create, params: {
        post: {
          title: "Foo",
          body: "Bar",
          parent_type: "Site",
          parent_id: site.id,
          blog_category_id: category.id,
          tag_list: "herons, birds"
        }
      }
      created = Post.last
      expect( created.blog_category ).to eq category
      expect( created.tag_list ).to match_array %w(herons birds)
    end
    it "should not save featured flags on a site other than the default" do
      other_site = Site.make!
      sign_in SiteAdmin.make!( site: other_site ).user
      expect do
        post :create, params: {
          post: { title: "Foo", body: "Bar", parent_type: "Site", parent_id: other_site.id, featured: "1" }
        }
      end.not_to change( Post, :count )
    end
    it "should claim the editor's uploads used in the body or as the cover" do
      user = SiteAdmin.make!( site: site ).user
      sign_in user
      body_image = PostImage.make!( user: user )
      cover = PostImage.make!( user: user )
      post :create, params: {
        post: {
          title: "Foo",
          body: "<img src=\"#{body_image.absolute_url( :large )}\">",
          parent_type: "Site",
          parent_id: site.id,
          cover_image_id: cover.id
        }
      }
      created = Post.last
      expect( created.cover_image ).to eq cover
      expect( body_image.reload.post ).to eq created
      expect( cover.reload.post ).to eq created
    end
  end
end

describe PostsController, "update" do
  let( :site_only_values ) do
    { featured_at: Time.now, mobile_featured_at: Time.now, blog_category_id: BlogCategory.make!.id }
  end
  describe "for user" do
    let( :user ) { User.make! }
    before { sign_in user }
    it "should work for owner" do
      p = Post.make!( user: user, parent: user )
      new_body = "This is a new body"
      put :update, params: { id: p.id, post: { body: new_body } }
      p.reload
      expect( p.body ).to eq new_body
    end
    it "should not work for non-owner" do
      other_user = User.make!
      p = Post.make!( parent: other_user, user: other_user )
      new_body = "This is a new body"
      put :update, params: { id: p.id, post: { body: new_body } }
      p.reload
      expect( p.body ).not_to eq new_body
    end
    %i[featured_at mobile_featured_at blog_category_id].each do | field |
      it "should not save #{field}" do
        p = Post.make!( user: user, parent: user )
        put :update, params: { id: p.id, post: { body: "New body", field => site_only_values[field] } }
        p.reload
        expect( p.body ).not_to eq "New body"
        expect( p[field] ).to be_nil
      end
    end
    it "should set the locale" do
      p = Post.make!( user: user, parent: user )
      put :update, params: { id: p.id, post: { locale: "fr" } }
      expect( p.reload.locale ).to eq "fr"
    end
    %i[featured_at mobile_featured_at blog_category_id].each do | field |
      it "should not save #{field} on a trip" do
        trip = Trip.make!( user: user )
        put :update, params: {
          id: trip.id,
          observations: [Observation.make!( user: user ).id],
          trip: { body: "New body", field => site_only_values[field] }
        }
        trip.reload
        expect( trip.body ).not_to eq "New body"
        expect( trip[field] ).to be_nil
      end
    end
  end
  describe "for project" do
    let( :user ) { make_user_with_privilege( UserPrivilege::ORGANIZER ) }
    before { sign_in user }
    it "should work or a project curator" do
      project = Project.make!( user: user )
      p = Post.make!( user: user, parent: project )
      new_body = "This is a new body"
      put :update, params: { id: p.id, post: { body: new_body } }
      p.reload
      expect( p.body ).to eq new_body
    end
    it "should not work for a normal user" do
      project = Project.make!
      p = Post.make!( user: project.user, parent: project )
      new_body = "This is a new body"
      put :update, params: { id: p.id, post: { body: new_body } }
      p.reload
      expect( p.body ).not_to eq new_body
    end
    %i[featured_at mobile_featured_at blog_category_id].each do | field |
      it "should not save #{field}" do
        p = Post.make!( user: user, parent: Project.make!( user: user ) )
        put :update, params: { id: p.id, post: { body: "New body", field => site_only_values[field] } }
        p.reload
        expect( p.body ).not_to eq "New body"
        expect( p[field] ).to be_nil
      end
    end
  end
  describe "for site" do
    it "should work or a site admin" do
      site = Site.make!
      user = make_admin
      sign_in user
      p = Post.make!( parent: site )
      new_body = "This is a new body"
      put :update, params: { id: p.id, post: { body: new_body } }
      p.reload
      expect( p.body ).to eq new_body
    end
    it "should not work for a normal user" do
      site = Site.make!
      user = User.make!
      sign_in user
      p = Post.make!( parent: site )
      new_body = "This is a new body"
      put :update, params: { id: p.id, post: { body: new_body } }
      p.reload
      expect( p.body ).not_to eq new_body
    end
    it "should let a site admin feature the post and set its cover" do
      site = Site.default
      sign_in SiteAdmin.make!( site: site ).user
      p = Post.make!( parent: site )
      cover = PostImage.make!( post: p, alt: "A heron" )
      put :update, params: {
        id: p.id,
        post: { featured_at: Time.now, mobile_featured_at: Time.now, cover_image_id: cover.id }
      }
      p.reload
      expect( p.featured_at ).not_to be_nil
      expect( p.mobile_featured_at ).not_to be_nil
      expect( p.cover_image ).to eq cover
    end
    it "should claim the editor's uploads used in the body or as the cover" do
      site = Site.make!
      user = SiteAdmin.make!( site: site ).user
      sign_in user
      p = Post.make!( :draft, parent: site, user: user )
      body_image = PostImage.make!( user: user )
      cover = PostImage.make!( user: user )
      put :update, params: {
        id: p.id,
        post: { body: "<img src=\"#{body_image.absolute_url( :large )}\">", cover_image_id: cover.id }
      }
      p.reload
      expect( p.cover_image ).to eq cover
      expect( body_image.reload.post ).to eq p
      expect( cover.reload.post ).to eq p
    end
    it "should not claim another user's uploads" do
      site = Site.make!
      user = SiteAdmin.make!( site: site ).user
      sign_in user
      p = Post.make!( :draft, parent: site, user: user )
      someone_elses = PostImage.make!
      put :update, params: {
        id: p.id,
        post: { body: "<img src=\"#{someone_elses.absolute_url( :large )}\">" }
      }
      expect( p.reload.body ).to include someone_elses.absolute_url( :large )
      expect( someone_elses.reload.post ).to be_nil
    end
    it "should let the post's author set featured flags without being a site editor" do
      site = Site.default
      author = User.make!
      sign_in author
      p = Post.make!( parent: site, user: author )
      put :update, params: { id: p.id, post: { featured_at: Time.now, mobile_featured_at: Time.now } }
      p.reload
      expect( p.featured_at ).not_to be_nil
      expect( p.mobile_featured_at ).not_to be_nil
    end
    describe "blog form fields" do
      render_views
      let( :site ) { Site.default }
      let( :legacy_body ) { "<p>Legacy <b>HTML</b> body\nwith a line break</p>" }
      let( :p ) { Post.make!( parent: site, body: legacy_body ) }
      before { sign_in SiteAdmin.make!( site: site ).user }

      it "saves category, tags and featured flags without changing the body" do
        category = BlogCategory.make!( site: site )
        put :update, params: {
          id: p.id,
          post: { blog_category_id: category.id, tag_list: "herons, birds", featured: "1", mobile_featured: "1" }
        }
        p.reload
        expect( p.blog_category ).to eq category
        expect( p.tag_list ).to match_array %w(herons birds)
        expect( p.featured_at ).not_to be_nil
        expect( p.mobile_featured_at ).not_to be_nil
        expect( p.body ).to eq legacy_body
      end

      it "clears the featured timestamps when unchecked" do
        p.update!( featured_at: Time.now, mobile_featured_at: Time.now )
        put :update, params: { id: p.id, post: { featured: "0", mobile_featured: "0" } }
        p.reload
        expect( p.featured_at ).to be_nil
        expect( p.mobile_featured_at ).to be_nil
      end

      def page_text
        Nokogiri::HTML( response.body ).text
      end

      it "re-renders the form with an error for another site's category" do
        put :update, params: { id: p.id, post: { blog_category_id: BlogCategory.make!( site: Site.make! ).id } }
        expect( response ).to be_successful
        expect( page_text ).to include p.errors.generate_message( :blog_category, :must_belong_to_post_site )
        expect( p.reload.blog_category ).to be_nil
      end

      it "re-renders the form with an error for an over-long tag list" do
        put :update, params: { id: p.id, post: { tag_list: Array.new( 100 ) {| i | "heron#{i}" }.join( ", " ) } }
        expect( response ).to be_successful
        expect( page_text ).to include p.errors.generate_message( :tag_list, :too_long )
        expect( p.reload.tag_list ).to be_empty
      end

      it "keeps the original featured timestamp when left checked" do
        featured_at = 3.days.ago.change( usec: 0 )
        p.update!( featured_at: featured_at )
        put :update, params: { id: p.id, post: { title: "New title", featured: "1" } }
        expect( p.reload.featured_at ).to eq featured_at
      end
    end
  end
end

describe PostsController, "post form blog fields" do
  render_views
  let( :blog_field_names ) { %w(post[blog_category_id] post[tag_list] post[featured] post[mobile_featured]) }

  def form_field_names
    Nokogiri::HTML( response.body ).css( "form.post_form [name]" ).map {| el | el["name"] }
  end

  it "shows the blog fields on a default site post with only that site's categories" do
    site = Site.default
    category = BlogCategory.make!( site: site )
    other_category = BlogCategory.make!( site: Site.make! )
    p = Post.make!( parent: site )
    sign_in SiteAdmin.make!( site: site ).user
    get :edit, params: { id: p.id }
    expect( form_field_names ).to include( *blog_field_names )
    options = Nokogiri::HTML( response.body ).css( "select[name='post[blog_category_id]'] option" ).map { _1["value"] }
    expect( options ).to include category.id.to_s
    expect( options ).not_to include other_category.id.to_s
  end

  it "shows the blog fields on a new default site post" do
    site = Site.default
    sign_in SiteAdmin.make!( site: site ).user
    get :new, params: { inat_site_id: site.id }
    expect( form_field_names ).to include( *blog_field_names )
  end

  it "doesn't show the blog fields on a post for a site other than the default" do
    site = Site.make!
    p = Post.make!( parent: site )
    sign_in SiteAdmin.make!( site: site ).user
    get :edit, params: { id: p.id }
    expect( response ).to be_successful
    expect( form_field_names & blog_field_names ).to be_empty
  end

  it "doesn't show the blog fields on a journal post" do
    user = User.make!
    p = Post.make!( parent: user, user: user )
    sign_in user
    get :edit, params: { id: p.id, login: user.login }
    expect( response ).to be_successful
    expect( form_field_names & blog_field_names ).to be_empty
  end

  it "doesn't show the blog fields on a project post" do
    user = make_user_with_privilege( UserPrivilege::ORGANIZER )
    project = Project.make!( user: user )
    p = Post.make!( parent: project, user: user )
    sign_in user
    get :edit, params: { id: p.id, project_id: project.id }
    expect( response ).to be_successful
    expect( form_field_names & blog_field_names ).to be_empty
  end
end

describe PostsController, "post form images panel" do
  render_views
  let( :site ) { Site.default }
  let( :editor ) { SiteAdmin.make!( site: site ).user }

  before { sign_in editor }

  def panel
    Nokogiri::HTML( response.body ).at_css( "form.post_form #PostImagesPanel" )
  end

  def panel_payload
    JSON.parse( panel["data-payload"] )
  end

  it "is on a new default site post, with its script and styles" do
    get :new, params: { inat_site_id: site.id }
    expect( panel_payload ).to eq( "images" => [], "coverImageId" => nil, "removedImageIds" => [] )
    expect( response.body ).to include "posts-images-panel-webpack"
    expect( response.body ).to match %r{posts/images_panel[^"]*\.css}
  end

  it "won't publish with a cover that has no alt text, and keeps the cover on the form" do
    p = Post.make!( :draft, parent: site, user: editor )
    cover = PostImage.make!( user: editor )
    put :update, params: { id: p.id, commit: I18n.t( :publish ), post: { cover_image_id: cover.id } }
    expect( p.reload.published_at ).to be_nil
    expect( response.body ).to include(
      I18n.t( "activerecord.errors.models.post.attributes.cover_image.needs_alt_text_to_publish" )
    )
    expect( panel_payload["coverImageId"] ).to eq cover.id
  end

  it "saves the cover's caption, credit and alt text sent with a new post, and publishes it" do
    cover = PostImage.make!( user: editor )
    post :create, params: {
      commit: I18n.t( :publish ),
      post: {
        title: "Foo",
        body: "Bar",
        parent_type: "Site",
        parent_id: site.id,
        cover_image_id: cover.id,
        image_fields: {
          cover.id => { caption: "A <em>heron</em>", attribution: "Photo © seastarya", alt: "A heron" }
        }
      }
    }
    expect( Post.last ).to have_attributes( cover_image: cover, published?: true )
    expect( cover.reload ).to have_attributes(
      caption: "A <em>heron</em>", attribution: "Photo © seastarya", alt: "A heron", post: Post.last
    )
  end

  it "keeps an unsaved cover, the panel's fields, unused uploads and removals on preview" do
    p = Post.make!( :draft, parent: site, user: editor )
    removed = PostImage.make!( post: p, user: editor )
    cover = PostImage.make!( user: editor )
    unused = PostImage.make!( user: editor )
    put :update, params: {
      id: p.id,
      commit: I18n.t( :preview ),
      post: {
        cover_image_id: cover.id,
        image_fields: { cover.id => { alt: "A heron" }, unused.id => { caption: "An egret" } },
        removed_image_ids: [removed.id]
      }
    }
    expect( panel_payload["images"].map {| image | image.slice( "id", "alt", "caption" ) } ).to eq [
      { "id" => cover.id, "alt" => "A heron", "caption" => nil },
      { "id" => unused.id, "alt" => nil, "caption" => "An egret" }
    ]
    expect( panel_payload["coverImageId"] ).to eq cover.id
    expect( p.reload.cover_image_id ).to be_nil
    expect( [cover.reload.alt, unused.reload.caption, removed.reload.post_id] ).to eq [nil, nil, p.id]
  end

  it "removes the cover when the form sends a blank cover" do
    p = Post.make!( :draft, parent: site, user: editor )
    p.update!( cover_image: PostImage.make!( post: p ) )
    put :update, params: { id: p.id, post: { cover_image_id: "" } }
    expect( p.reload.cover_image_id ).to be_nil
  end

  it "isn't on a post for a site other than the default" do
    other_site = Site.make!
    sign_in SiteAdmin.make!( site: other_site ).user
    get :edit, params: { id: Post.make!( parent: other_site ).id }
    expect( response ).to be_successful
    expect( panel ).to be_nil
    expect( response.body ).not_to include "posts-images-panel-webpack"
  end

  it "isn't on a journal post" do
    user = User.make!
    sign_in user
    get :edit, params: { id: Post.make!( parent: user, user: user ).id, login: user.login }
    expect( response ).to be_successful
    expect( panel ).to be_nil
  end
end

describe PostsController, "post form formatting" do
  render_views

  def checked_formatting
    Nokogiri::HTML( response.body ).at_css( "input[name='post[preferred_formatting]'][checked]" )["value"]
  end

  it "defaults to no formatting on a new default site post" do
    site = Site.default
    sign_in SiteAdmin.make!( site: site ).user
    get :new, params: { inat_site_id: site.id }
    expect( checked_formatting ).to eq Post::FORMATTING_NONE
  end

  it "keeps a formatting passed for a new default site post" do
    site = Site.default
    sign_in SiteAdmin.make!( site: site ).user
    get :new, params: { inat_site_id: site.id, post: { preferred_formatting: Post::FORMATTING_SIMPLE } }
    expect( checked_formatting ).to eq Post::FORMATTING_SIMPLE
  end

  it "defaults to simple formatting on a new post for a site other than the default" do
    site = Site.make!
    sign_in SiteAdmin.make!( site: site ).user
    get :new, params: { inat_site_id: site.id }
    expect( checked_formatting ).to eq Post::FORMATTING_SIMPLE
  end

  it "defaults to simple formatting on a new journal post" do
    user = User.make!
    sign_in user
    get :new, params: { login: user.login }
    expect( checked_formatting ).to eq Post::FORMATTING_SIMPLE
  end
end

describe PostsController, "post form buttons" do
  render_views
  let( :user ) { User.make! }

  before { sign_in user }

  def buttons
    Nokogiri::HTML( response.body ).css( "form.post_form input[type='submit']" ).map {| button | button["value"] }
  end

  it "still offers to publish a draft that couldn't be published" do
    draft = Post.make!( :draft, user: user, parent: user )
    put :update, params: { id: draft.id, commit: I18n.t( :publish ), post: { title: "" } }
    expect( draft.reload.published_at ).to be_nil
    expect( buttons.first( 2 ) ).to eq [I18n.t( :save_draft ), I18n.t( :publish )]
  end

  it "still offers to unpublish a published post that couldn't be unpublished" do
    published = Post.make!( user: user, parent: user )
    put :update, params: { id: published.id, commit: I18n.t( :unpublish ), post: { title: "" } }
    expect( published.reload.published_at ).not_to be_nil
    expect( buttons.first( 2 ) ).to eq [I18n.t( :save ), I18n.t( :unpublish )]
  end
end

describe PostsController, "for projects" do
  let( :project ) { Project.make! }
  describe "edit" do
    let( :post ) { Post.make!( parent: project, user: project.user ) }
    def expect_post_to_be_editable_by( user )
      sign_in user
      get :edit, params: { id: post.id }
      expect( response.response_code ).to eq 200
    end
    it "should work for post author" do
      expect_post_to_be_editable_by post.user
    end
    it "should work for project managers" do
      pu = ProjectUser.make!( project: project, role: ProjectUser::MANAGER )
      expect_post_to_be_editable_by pu.user
    end
    it "should work for project curators" do
      pu = ProjectUser.make!( project: project, role: ProjectUser::CURATOR )
      expect_post_to_be_editable_by pu.user
    end
  end
end

describe PostsController, "show" do
  let( :user ) { User.make! }
  it "should use the first image as the shareable_image_url regardless of quote style" do
    single_quote_url = "https://www.inaturalist.org/img/single_quote.png"
    double_quote_url = "https://www.inaturalist.org/img/double_quote.png"
    body = <<-HTML
      This is some text
      <img src='#{single_quote_url}' />
      <img src="#{double_quote_url}" />
    HTML
    post = Post.make!( parent: user, body: body )
    get :show, params: { id: post.id }
    expect( assigns( :shareable_image_url ) ).to eq single_quote_url
  end

  describe "spam comments" do
    render_views
    it "should not render" do
      post = Post.make!( parent: user )
      c = Comment.make!( parent: post )
      Flag.make!( flaggable: c, flag: Flag::SPAM )
      get :show, params: { id: post.id }
      expect( response.body ).not_to include c.body
    end
  end

  describe "side navigation" do
    render_views

    let( :journal_post ) { Post.make!( parent: user ) }

    it "drops the summary and description links" do
      get :show, params: { id: journal_post.id }
      expect( response.body ).not_to include "href=\"#summary\""
      expect( response.body ).not_to include "href=\"#description\""
    end

    it "renders the comments link with its count in both the side and inline navs" do
      2.times { Comment.make!( parent: journal_post ) }
      get :show, params: { id: journal_post.id }
      html = Nokogiri::HTML( response.body )
      %w(.post-nav-side .post-nav-inline).each do | nav |
        expect( html.css( "#{nav} a[href='#comments']" ).text ).to eq "2 comments"
      end
    end

    it "omits the navs when there is nothing to link to" do
      get :show, params: { id: journal_post.id }
      html = Nokogiri::HTML( response.body )
      expect( html.css( "a[href='#comments']" ) ).to be_empty
      expect( html.css( ".post-nav" ) ).to be_empty
    end

    it "links to observations when the post has some" do
      journal_post.observations << Observation.make!( user: user )
      get :show, params: { id: journal_post.id }
      html = Nokogiri::HTML( response.body )
      expect( html.css( ".post-nav-inline a[href='#observations']" ) ).not_to be_empty
    end

    it "renders the post nav for a blog post when blog_v2 is off" do
      site_post = Post.make!( parent: Site.make!, user: user )
      Comment.make!( parent: site_post )
      get :show, params: { id: site_post.id }
      expect( response ).to be_successful
      expect( Nokogiri::HTML( response.body ).css( ".post-nav-inline" ) ).not_to be_empty
    end
  end

  describe "templates" do
    it "renders the blog page for a Site post when blog_v2 is on" do
      Flipper.enable( :blog_v2 )
      get :show, params: { id: Post.make!( parent: Site.make!, user: user ).id }
      expect( response ).to render_template( :show_blog )
    end

    it "keeps the shared page for a Site post when blog_v2 is off" do
      get :show, params: { id: Post.make!( parent: Site.make!, user: user, published_at: 1.hour.ago ).id }
      expect( response ).to render_template( :show )
      expect( response ).not_to render_template( :show_blog )
    end

    it "renders the blog page only for users blog_v2 is enabled for" do
      staff = User.make!
      Flipper.enable_actor( :blog_v2, staff )
      blog_post = Post.make!( parent: Site.make!, user: user, published_at: 1.hour.ago )
      sign_in staff
      get :show, params: { id: blog_post.id }
      expect( response ).to render_template( :show_blog )
      sign_out staff
      sign_in User.make!
      get :show, params: { id: blog_post.id }
      expect( response ).not_to render_template( :show_blog )
    end

    it "keeps the shared page for a journal post" do
      get :show, params: { id: Post.make!( parent: user, user: user ).id, login: user.login }
      expect( response ).to render_template( :show )
      expect( response ).not_to render_template( :show_blog )
    end

    it "keeps the shared page for a project post" do
      project = Project.make!
      get :show, params: { id: Post.make!( parent: project, user: project.user ).id, project_id: project.id }
      expect( response ).to render_template( :show )
      expect( response ).not_to render_template( :show_blog )
    end
  end
end

describe PostsController, "show for a blog post" do
  render_views
  let( :site ) { Site.default }
  let( :author ) { User.make! }
  let( :blog_post ) { Post.make!( parent: site, user: author, published_at: 1.hour.ago ) }

  before do
    Flipper.enable( :blog_v2 )
    controller.request.host = URI.parse( site.url ).host
  end

  def html
    Nokogiri::HTML( response.body )
  end

  def show( post = blog_post )
    get :show, params: { id: post.id }
  end

  def add_cover( post, attrs = {} )
    cover = PostImage.make!( { post: post, user: post.user, alt: "A heron on a rock" }.merge( attrs ) )
    post.update!( cover_image: cover )
    cover
  end

  describe "other posts" do
    it "lists the 3 newest other published posts from the same site" do
      newest = [1, 2, 3].map {| d | Post.make!( parent: site, user: author, published_at: d.days.ago ) }
      older = Post.make!( parent: site, user: author, published_at: 10.days.ago )
      draft = Post.make!( parent: site, user: author, published_at: nil )
      other_site = Post.make!( parent: Site.make!, user: author, published_at: 1.minute.ago )
      show
      expect( assigns( :other_posts ) ).to eq newest
      expect( assigns( :other_posts ) ).not_to include( blog_post, older, draft, other_site )
      expect( html.css( ".post-card" ).size ).to eq 3
    end

    it "skips the journal prev/next lookups" do
      Post.make!( parent: site, user: author, published_at: 1.day.ago )
      Post.make!( parent: site, user: author, published_at: 1.minute.ago )
      show
      expect( assigns( :prev ) ).to be_nil
      expect( assigns( :next ) ).to be_nil
    end

    it "links to the blog archive" do
      Post.make!( parent: site, user: author, published_at: 1.day.ago )
      show
      expect( html.at_css( "a[href='#{archives_site_posts_path}']" ) ).not_to be_nil
    end
  end

  describe "deleted author" do
    it "renders with a deleted user byline" do
      blog_post
      User.where( id: author.id ).delete_all
      show
      expect( response ).to be_successful
      expect( html.at_css( ".post-article__byline" ).text ).to include I18n.t( :deleted_user )
    end
  end

  describe "a post from another site" do
    let( :other_site ) { Site.make! }
    let( :other_post ) { Post.make!( parent: other_site, user: author, published_at: 1.hour.ago ) }

    before { Post.make!( parent: other_site, user: author, published_at: 1.day.ago ) }

    it "links back to that site's blog" do
      show( other_post )
      expect( html.at_css( ".post-article__back" )["href"] ).to eq "#{other_site.url}#{site_posts_path}"
    end

    it "links to that site's archive" do
      show( other_post )
      expect( html.at_css( ".post-other-posts__archive" )["href"] ).to eq "#{other_site.url}#{archives_site_posts_path}"
    end

    it "links its other post cards to that site" do
      show( other_post )
      expect( html.css( ".post-card" ).map {| a | a["href"] } ).to all( start_with( other_site.url ) )
    end

    it "keeps relative links for the current site's posts" do
      show
      expect( html.at_css( ".post-article__back" )["href"] ).to eq site_posts_path
    end
  end

  describe "link previews" do
    it "uses the cover image for og:image" do
      cover = add_cover( blog_post )
      show
      expect( assigns( :shareable_image_url ) ).to include cover.file.url( :large ).split( "?" ).first
    end

    it "includes the cover's dimensions" do
      add_cover( blog_post, width: 1024, height: 538 )
      show
      expect( html.at_css( "meta[property='og:image:width']" )["content"] ).to eq "1024"
      expect( html.at_css( "meta[property='og:image:height']" )["content"] ).to eq "538"
    end

    it "gives the large style's dimensions, not the original's" do
      add_cover( blog_post, width: 2048, height: 1076 )
      show
      expect( html.at_css( "meta[property='og:image:width']" )["content"] ).to eq "1024"
      expect( html.at_css( "meta[property='og:image:height']" )["content"] ).to eq "538"
    end

    it "omits dimensions the cover doesn't have" do
      add_cover( blog_post, width: nil, height: nil )
      show
      expect( html.at_css( "meta[property^='og:image:']" ) ).to be_nil
    end

    it "falls back to the first body image without a cover" do
      post = Post.make!( parent: site, user: author, body: "<img src='https://example.org/a.png'>" )
      show( post )
      expect( assigns( :shareable_image_url ) ).to eq "https://example.org/a.png"
    end
  end

  describe "cover" do
    it "shows the hero with its alt text and a caption of caption and attribution" do
      add_cover( blog_post, caption: "Riverweed on a rock", attribution: "Photo © seastarya, CC BY-NC" )
      show
      expect( html.at_css( ".post-article__hero img" )["alt"] ).to eq "A heron on a rock"
      expect( html.at_css( ".post-article__hero figcaption" ).text.squish ).to eq(
        "Riverweed on a rock. Photo © seastarya, CC BY-NC"
      )
    end

    it "shows either caption part alone" do
      add_cover( blog_post, attribution: "Photo © seastarya" )
      show
      expect( html.at_css( ".post-article__hero figcaption" ).text.squish ).to eq "Photo © seastarya"
    end

    it "keeps emphasis in the caption, and no other HTML" do
      add_cover( blog_post, caption: "<em onclick=\"x()\">Marathrum</em> <a href=\"/x\">link</a><script>x()</script>" )
      show
      caption = html.at_css( ".post-article__hero figcaption" )
      expect( caption.css( "*" ).map( &:name ) ).to eq ["em"]
      expect( caption.at_css( "em" ).attributes ).to be_empty
    end

    it "has no caption when caption and attribution are empty" do
      add_cover( blog_post )
      show
      expect( html.at_css( ".post-article__hero figcaption" ) ).to be_nil
    end

    it "has no hero without a cover" do
      show
      expect( html.at_css( ".post-article__hero" ) ).to be_nil
    end
  end

  describe "category and tags" do
    it "links the category label to its category page and tags to search" do
      category = BlogCategory.make!( site: site, label: "Behind the Observation" )
      blog_post.update!( blog_category: category, tag_list: "herons, rivers" )
      show
      link = html.at_css( ".post-article__category a" )
      expect( link.text.squish ).to eq "Behind the Observation"
      expect( link["href"] ).to end_with category_site_posts_path( category.slug )
      expect( html.css( ".post-article__tags li a" ).map {| a | a.text.squish } ).to match_array %w(herons rivers)
    end

    it "has no category label without a category" do
      show
      expect( html.at_css( ".post-article__category" ) ).to be_nil
    end

    it "has no tags row without tags" do
      show
      expect( html.at_css( ".post-article__tags" ) ).to be_nil
    end
  end

  describe "body" do
    it "renders inside the post content" do
      show
      content = html.at_css( ".post-article__content" )
      expect( content["tabindex"] ).to be_nil
      expect( content.text ).to include blog_post.body
    end

    it "renders tables as written" do
      blog_post.update!( body: "<table><tr><td>a</td></tr></table><p>between</p><table><tr><td>b</td></tr></table>" )
      show
      expect( html.css( ".post-article__content > table" ).map( &:text ) ).to eq %w(a b)
    end
  end

  describe "comments" do
    it "offers to read all comments when there are some" do
      2.times { Comment.make!( parent: blog_post ) }
      show
      expect( html.at_css( ".post-comments summary" ).text.squish ).to include "Read all 2 comments"
    end

    it "keeps comments closed for logged-out readers" do
      Comment.make!( parent: blog_post )
      show
      expect( html.at_css( ".post-comments__details" )["open"] ).to be_nil
    end

    it "opens comments for signed-in readers" do
      sign_in User.make!
      Comment.make!( parent: blog_post )
      show
      expect( html.at_css( ".post-comments__details" )["open"] ).not_to be_nil
    end

    it "says there are no comments yet" do
      show
      expect( html.at_css( ".post-comments summary" ) ).to be_nil
      expect( html.at_css( ".post-comments" ).text ).to include "No comments yet"
    end

    it "asks logged-out readers to sign in" do
      show
      expect( html.at_css( ".post-comments a[href='#{login_path}']" ).text.squish ).to eq "Sign in to comment"
      expect( html.at_css( ".post-comments form" ) ).to be_nil
    end

    it "gives signed-in readers the comment form" do
      sign_in make_user_with_privilege( UserPrivilege::INTERACTION )
      Comment.make!( parent: blog_post )
      show
      form = html.at_css( ".post-comments form" )
      expect( form.at_css( "input[type=submit]" )["value"] ).to eq "Post comment"
      expect( form.text ).not_to include "Preview"
    end

    it "says comments are disabled instead of inviting readers to comment" do
      blog_post.update!( prefers_no_comments: true )
      show
      expect( html.at_css( ".post-comments" ).text ).to include "Comments have been disabled"
      expect( html.at_css( ".post-comments" ).text ).not_to include "No comments yet"
      expect( html.at_css( ".post-comments a[href='#{login_path}']" ) ).to be_nil
    end

    it "says comments are disabled under existing comments" do
      Comment.make!( parent: blog_post )
      blog_post.update!( prefers_no_comments: true )
      show
      expect( html.at_css( ".post-comments summary" ) ).not_to be_nil
      expect( html.at_css( ".post-comments" ).text ).to include "Comments have been disabled"
    end

    it "hides flagged comments" do
      c = Comment.make!( parent: blog_post )
      Flag.make!( flaggable: c, flag: Flag::INAPPROPRIATE )
      show
      expect( response.body ).not_to include c.body
    end

    it "marks flagged comments for curators" do
      c = Comment.make!( parent: blog_post )
      Flag.make!( flaggable: c, flag: Flag::INAPPROPRIATE )
      sign_in make_curator
      show
      expect( html.at_css( "#activity_comment_#{c.uuid} a[href='#{comment_flags_path( c )}']" ) ).not_to be_nil
    end

    it "does not mark unflagged comments for curators" do
      c = Comment.make!( parent: blog_post )
      sign_in make_curator
      show
      expect( html.at_css( "a[href='#{comment_flags_path( c )}']" ) ).to be_nil
    end
  end

  describe "without Bootstrap" do
    it "renders the page outside Bootstrap's scope" do
      show
      expect( html.at_css( ".post-page" ).ancestors( ".bootstrap" ) ).to be_empty
    end

    it "keeps Bootstrap's scope for journal posts" do
      get :show, params: { id: Post.make!( parent: author, user: author, published_at: 1.hour.ago ).id }
      expect( html.at_css( "#wrapper.bootstrap" ) ).not_to be_nil
    end

    it "uses no Bootstrap component classes" do
      commenter = make_user_with_privilege( UserPrivilege::INTERACTION )
      Comment.make!( parent: blog_post, user: commenter )
      sign_in author
      show
      page = html.at_css( ".post-page" )
      expect( page.css( ".btn, .alert, .form-control, [data-toggle]" ) ).to be_empty
    end

    it "marks an unpublished post as a preview with a notice" do
      sign_in author
      show( Post.make!( parent: site, user: author, published_at: nil ) )
      expect( html.at_css( ".post-page > .inat-notice" )&.text&.squish ).to eq "Preview"
    end

    it "gives the comment form a labeled textarea and shared buttons" do
      sign_in make_user_with_privilege( UserPrivilege::INTERACTION )
      show
      form = html.at_css( ".post-comments form" )
      textarea = form.at_css( "textarea.inat-input" )
      expect( form.at_css( "label[for='#{textarea['id']}']" ).text.squish ).to eq "Add a comment"
      expect( form.at_css( "input[type=submit].inat-button--primary" )["value"] ).to eq "Post comment"
      expect( form.at_css( ".commentpreviewbutton" ) ).to be_nil
    end

    it "asks readers who can't interact yet to confirm their email instead of showing the form" do
      sign_in User.make!
      show
      comments = html.at_css( ".post-comments" )
      expect( comments.at_css( "form textarea" ) ).to be_nil
      expect( comments.at_css( "a.inat-button.emailConfirmationModalTrigger" ) ).not_to be_nil
    end

    describe "a comment" do
      let( :commenter ) { User.make! }
      let!( :comment ) { Comment.make!( parent: blog_post, user: commenter, body: "What a cool plant!" ) }

      def comment_item
        html.at_css( "#activity_comment_#{comment.uuid}.post-comment" )
      end

      it "shows the commenter, when they commented and what they said" do
        show
        expect( comment_item.at_css( ".post-comment__who" )["href"] ).to eq person_path( commenter )
        expect( comment_item.at_css( ".post-comment__who" ).text.squish ).to eq commenter.login
        expect( comment_item.at_css( "time" )["datetime"] ).to eq comment.created_at.iso8601
        expect( comment_item.at_css( ".post-comment__body" ).text ).to include "What a cool plant!"
      end

      it "lets the commenter edit and delete it" do
        sign_in commenter
        show
        links = comment_item.css( ".post-comment__actions a" ).map {| a | a.text.squish }
        expect( links ).to include( "Edit", "Delete" )
      end

      it "lets other signed-in readers flag it but not edit it" do
        sign_in User.make!
        show
        links = comment_item.css( ".post-comment__actions a" ).map {| a | a.text.squish }
        expect( links ).to include "Flag"
        expect( links ).not_to include "Edit"
      end

      it "shows no actions to logged-out readers" do
        show
        expect( comment_item.at_css( ".post-comment__actions" ) ).to be_nil
      end

      it "hides the text of a hidden comment from other readers" do
        ModeratorAction.make!( resource: comment, action: ModeratorAction::HIDE )
        show
        expect( comment_item.text ).not_to include "What a cool plant!"
        expect( comment_item.text ).to include "Content Hidden"
      end
    end
  end

  describe "kept features" do
    it "shows the edit button to its author" do
      sign_in author
      show
      expect( html.at_css( ".post-article__title-row a.inat-button" )&.text ).to eq "Edit"
    end

    it "hides the edit button from other users" do
      sign_in User.make!
      show
      expect( html.at_css( ".post-article__title-row a" ) ).to be_nil
    end

    it "shows linked observations" do
      blog_post.observations << Observation.make!
      show
      expect( html.at_css( "#observations" ) ).not_to be_nil
    end

    it "links each tag to the blog search for that tag" do
      blog_post.update!( tag_list: "riverweeds" )
      show
      link = html.at_css( ".post-article__tags a" )
      expect( link.text ).to eq "riverweeds"
      expect( link["href"] ).to end_with search_site_posts_path( tag: "riverweeds" )
    end
  end
end

describe PostsController, "blog index json search" do
  elastic_models( Post )
  let( :site ) { Site.default }

  def json
    JSON.parse( response.body )
  end

  it "searches with q" do
    match = Post.make!( parent: site, published_at: 1.hour.ago, title: "Pink riverweeds" )
    Post.make!( parent: site, published_at: 1.hour.ago, title: "Snails" )
    get :index, format: :json, params: { q: "riverweeds" }
    expect( json.map {| p | p["id"] } ).to eq [match.id]
    expect( response.headers["X-Total-Entries"].to_i ).to eq 1
  end

  it "filters by exact tag" do
    tagged = Post.make!( parent: site, published_at: 1.hour.ago, tag_list: "riverweeds" )
    Post.make!( parent: site, published_at: 1.hour.ago, tag_list: "riverweeds-of-chile" )
    get :index, format: :json, params: { tag: "riverweeds" }
    expect( json.map {| p | p["id"] } ).to eq [tagged.id]
  end

  it "only searches the site's own posts" do
    Post.make!( parent: Site.make!, published_at: 1.hour.ago, title: "Pink riverweeds" )
    journal_author = User.make!
    Post.make!( parent: journal_author, user: journal_author, published_at: 1.hour.ago, title: "Pink riverweeds" )
    get :index, format: :json, params: { q: "riverweeds" }
    expect( json ).to be_empty
  end
end

describe PostsController, "blog search" do
  elastic_models( Post )
  render_views
  let( :site ) { Site.default }

  before { Flipper.enable( :blog_v2 ) }

  def html
    Nokogiri::HTML( response.body )
  end

  def card_hrefs
    html.css( "#BlogPostList .post-card" ).map {| a | a["href"] }
  end

  it "is not found without blog_v2" do
    Flipper.disable( :blog_v2 )
    get :blog_search
    expect( response ).to have_http_status :not_found
  end

  it "is not indexed by crawlers" do
    get :blog_search, params: { q: "riverweeds" }
    expect( html.at_css( "meta[name='robots']" )["content"] ).to eq "noindex, follow"
  end

  it "links back to the blog and labels the search input" do
    get :blog_search
    expect( html.at_css( "a.post-article__back[href$='#{site_posts_path}']" ) ).not_to be_nil
    expect( html.at_css( "h1" ).text ).to eq "Search the blog"
    input = html.at_css( "form[role='search'][method='get'] input[name='q']" )
    expect( html.at_css( "label[for='#{input['id']}']" ).text.strip ).to eq "Search for posts by keyword"
  end

  describe "without a query" do
    it "links to each category with posts" do
      category = BlogCategory.make!( site: site )
      Post.make!( parent: site, published_at: 1.hour.ago, blog_category: category )
      get :blog_search
      expect( html.at_css( ".blog-search__browse a[href='/blog/category/#{category.slug}']" ) ).not_to be_nil
      expect( card_hrefs ).to be_empty
      expect( html.at_css( ".post-list-count" ) ).to be_nil
    end
  end

  describe "with q" do
    it "lists matching site posts as list cards with a count" do
      match = Post.make!( parent: site, published_at: 1.hour.ago, title: "Pink riverweeds" )
      Post.make!( parent: site, published_at: 1.hour.ago, title: "Snails" )
      get :blog_search, params: { q: "riverweeds" }
      expect( card_hrefs ).to eq [site_post_path( match )]
      expect( html.at_css( ".post-card.post-card--list" ) ).not_to be_nil
      expect( html.at_css( ".post-list-count" ).text.strip ).to eq "1 post"
      expect( html.at_css( "input[name='q']" )["value"] ).to eq "riverweeds"
    end

    it "pages 9 at a time with a next page link" do
      10.times {| i | Post.make!( parent: site, published_at: i.hours.ago, title: "Riverweeds #{i}" ) }
      get :blog_search, params: { q: "riverweeds" }
      expect( card_hrefs.size ).to eq 9
      expect( html.at_css( ".post-list-count" ).text.strip ).to eq "10 posts"
      expect( html.at_css( "a[href$='#{search_site_posts_path( q: 'riverweeds', page: 2 )}']" ) ).not_to be_nil
    end

    describe "on a later page" do
      let!( :posts ) do
        Array.new( 10 ) {| i | Post.make!( parent: site, published_at: i.hours.ago, title: "Riverweeds #{i}" ) }
      end

      it "renders only that page without JS" do
        get :blog_search, params: { q: "riverweeds", page: 2 }
        expect( card_hrefs ).to eq [site_post_path( posts.last )]
      end

      it "seeds the React list with every page up to it" do
        get :blog_search, params: { q: "riverweeds", page: 2 }
        payload = assigns( :blog_payload )
        expect( payload[:posts].map {| p | p["id"] } ).to eq posts.map( &:id )
        expect( payload ).to include( page: 2, totalEntries: 10 )
      end

      it "seeds at most BLOG_MAX_SEEDED_PAGES pages" do
        stub_const( "PostsController::BLOG_MAX_SEEDED_PAGES", 1 )
        get :blog_search, params: { q: "riverweeds", page: 2 }
        payload = assigns( :blog_payload )
        expect( payload[:posts].map {| p | p["id"] } ).to eq posts.first( 9 ).map( &:id )
        expect( payload ).to include( page: 1 )
      end
    end

    it "says when nothing matches" do
      get :blog_search, params: { q: "pangolin" }
      expect( html.at_css( ".post-list-empty" ).text.strip ).to eq "No posts match “pangolin”. Try another word."
    end

    it "seeds the React list with the results" do
      match = Post.make!( parent: site, published_at: 1.hour.ago, title: "Pink riverweeds" )
      get :blog_search, params: { q: "riverweeds" }
      payload = assigns( :blog_payload )
      expect( payload[:posts].map {| p | p["id"] } ).to eq [match.id]
      expect( payload ).to include( q: "riverweeds", totalEntries: 1, syncUrl: "search", defaultLayout: "list" )
    end
  end

  describe "layout cookie" do
    let!( :match ) { Post.make!( parent: site, published_at: 1.hour.ago, title: "Pink riverweeds" ) }

    it "renders the remembered layout" do
      cookies[:blog_post_list_layout] = "grid"
      get :blog_search, params: { q: "riverweeds" }
      expect( assigns( :blog_payload ) ).to include( defaultLayout: "grid" )
      expect( html.at_css( "#BlogPostList .post-list.post-list--grid" ) ).not_to be_nil
      expect( html.at_css( ".post-card--list" ) ).to be_nil
    end

    it "ignores an unknown layout" do
      cookies[:blog_post_list_layout] = "carousel"
      get :blog_search, params: { q: "riverweeds" }
      expect( assigns( :blog_payload ) ).to include( defaultLayout: "list" )
      expect( html.at_css( ".post-list.post-list--list .post-card--list" ) ).not_to be_nil
    end
  end

  describe "layout cookie" do
    let!( :match ) { Post.make!( parent: site, published_at: 1.hour.ago, title: "Pink riverweeds" ) }

    it "renders the remembered layout" do
      cookies[:blog_post_list_layout] = "grid"
      get :blog_search, params: { q: "riverweeds" }
      expect( assigns( :blog_payload ) ).to include( defaultLayout: "grid" )
      expect( html.at_css( "#BlogPostList .post-list.post-list--grid" ) ).not_to be_nil
      expect( html.at_css( ".post-card--list" ) ).to be_nil
    end

    it "ignores an unknown layout" do
      cookies[:blog_post_list_layout] = "carousel"
      get :blog_search, params: { q: "riverweeds" }
      expect( assigns( :blog_payload ) ).to include( defaultLayout: "list" )
      expect( html.at_css( ".post-list.post-list--list .post-card--list" ) ).not_to be_nil
    end
  end

  describe "with tag" do
    it "lists only posts with that exact tag and names it in the count" do
      tagged = Post.make!( parent: site, published_at: 1.hour.ago, tag_list: "riverweeds" )
      Post.make!( parent: site, published_at: 1.hour.ago, title: "Riverweeds", tag_list: "snails" )
      get :blog_search, params: { tag: "riverweeds" }
      expect( card_hrefs ).to eq [site_post_path( tagged )]
      expect( html.at_css( ".post-list-count" ).text.strip ).to eq "1 post tagged riverweeds"
      expect( html.at_css( "form[role='search'] input[name='tag']" )["value"] ).to eq "riverweeds"
    end
  end
end

describe PostsController, "edit" do
  let( :user ) { create :user }
  let( :user_post ) { create :post, user: user, parent: user }
  before { sign_in( user ) }

  it "should allow a post author to preview their own post" do
    get :edit, params: { login: user.login, id: user_post.id, preview: true }
    expect( response.response_code ).to eq 200
  end
  it "should not allow a user to preview another user's post" do
    other_user = create :user
    other_user_post = create :post, user: other_user, parent: other_user
    get :edit, params: { login: user.login, id: other_user_post.id, preview: true }
    expect( response.response_code ).to be >= 300
  end
end

describe PostsController, "search" do
  elastic_models( Post )

  let!( :site_post ) { Post.make!( body: "this is the post body", parent: Site.default ) }
  let( :user ) { User.make! }
  let!( :user_post ) { Post.make!( body: "this is the post body", parent: user ) }

  shared_examples_for "a post search" do
    it "returns matching site posts" do
      get :search, params: { q: "post body" }
      expect( assigns( :posts ).to_a ).to eq [site_post]
    end

    it "returns nothing on non-matching posts" do
      get :search, params: { q: "nonsense" }
      expect( assigns( :posts ).to_a ).to eq []
    end

    it "returns matching user posts" do
      get :search, params: { q: "post body", post: { parent_type: "User", parent_id: user.id } }
      expect( assigns( :posts ).to_a ).to eq [user_post]
    end

    it "returns nothing on non-matching user posts" do
      get :search, params: { q: "nonsense", post: { parent_type: "User", parent_id: user.id } }
      expect( assigns( :posts ).to_a ).to eq []
    end

    it "returns matching project posts" do
      project = Project.make!
      project_post = Post.make!( body: "this is the post body", user: project.user, parent: project )
      get :search, params: { q: "post body", project_id: project.id }
      expect( assigns( :posts ).to_a ).to eq [project_post]
    end

    it "excludes posts flagged as spam" do
      Flag.make!( flaggable: site_post, flag: Flag::SPAM )
      get :search, params: { q: "post body" }
      expect( assigns( :posts ).to_a ).to eq []
    end

    it "renders matching posts as JSON" do
      get :search, format: :json, params: { q: "post body" }
      expect( JSON.parse( response.body ).map {| post | post["id"] } ).to eq [site_post.id]
    end

    it "sets pagination headers" do
      Post.make!( body: "another post body", parent: Site.default )
      get :search, params: { q: "post body", per_page: 1 }
      expect( assigns( :posts ).size ).to eq 1
      expect( response.headers["X-Total-Entries"] ).to eq "2"
      expect( response.headers["X-Per-Page"] ).to eq "1"
    end
  end

  context "with blog_v2_search enabled" do
    before { Flipper.enable( :blog_v2_search ) }

    it_behaves_like "a post search"

    it "matches the author's login" do
      get :search, params: { q: site_post.user.login }
      expect( assigns( :posts ) ).to eq [site_post]
    end

    it "tolerates a typo" do
      get :search, params: { q: "post bodu" }
      expect( assigns( :posts ) ).to eq [site_post]
    end

    it "excludes posts by spammers" do
      without_delay { site_post.user.update!( spammer: true ) }
      get :search, params: { q: "post body" }
      expect( assigns( :posts ) ).to eq []
    end
  end

  context "with blog_v2_search disabled" do
    it_behaves_like "a post search"

    it "does not query Elasticsearch" do
      expect( PostSearch ).not_to receive( :new )
      get :search, params: { q: "post body" }
    end
  end
end

describe PostsController, "archives" do
  render_views
  let( :user ) { User.make! }
  before { sign_in user }

  it "renders an empty site blog month for a logged in user" do
    get :archives, params: { year: 2000, month: 1 }
    expect( response ).to be_successful
  end

  it "offers to add a post on the user's own empty journal month" do
    get :archives, params: { login: user.login, year: 2000, month: 1 }
    expect( response.body ).to include new_post_path( user.login )
  end

  describe "bare site blog archives" do
    it "keeps the old page without blog_v2" do
      get :archives
      expect( response ).to render_template( :archives )
    end

    it "redirects to the newest year with posts when blog_v2 is on" do
      Flipper.enable( :blog_v2 )
      Post.make!( parent: Site.default, published_at: Time.zone.local( 2024, 6, 1 ) )
      Post.make!( parent: Site.default, published_at: Time.zone.local( 2022, 6, 1 ) )
      get :archives
      expect( response ).to redirect_to archives_by_year_site_posts_path( 2024 )
      expect( response ).to have_http_status :found
    end

    it "redirects to the current year when there are no posts" do
      Flipper.enable( :blog_v2 )
      get :archives
      expect( response ).to redirect_to archives_by_year_site_posts_path( Time.now.year )
    end
  end

  it "keeps the site blog month page when blog_v2 is on" do
    Flipper.enable( :blog_v2 )
    get :archives, params: { year: 2000, month: 1 }
    expect( response ).to render_template( :archives )
  end

  it "keeps journal archives when blog_v2 is on" do
    Flipper.enable( :blog_v2 )
    get :archives, params: { login: user.login }
    expect( response ).to render_template( :archives )
  end
end

describe PostsController, "blog archive" do
  render_views
  let( :site ) { Site.default }

  before { Flipper.enable( :blog_v2 ) }

  def html
    Nokogiri::HTML( response.body )
  end

  def card_hrefs
    html.css( ".post-card" ).map {| a | a["href"] }
  end

  def at( year, month, day = 1 )
    Time.zone.local( year, month, day, 12 )
  end

  it "is not found without blog_v2" do
    Post.make!( parent: site, published_at: at( 2024, 6 ) )
    Flipper.disable( :blog_v2 )
    get :blog_archive, params: { year: 2024 }
    expect( response ).to have_http_status :not_found
  end

  it "lists that year's blog posts grouped by month, newest first" do
    june_early = Post.make!( parent: site, published_at: at( 2024, 6, 2 ) )
    june_late = Post.make!( parent: site, published_at: at( 2024, 6, 20 ) )
    march = Post.make!( parent: site, published_at: at( 2024, 3, 5 ) )
    Post.make!( parent: site, published_at: at( 2023, 12, 31 ) )
    Post.make!( parent: site, published_at: nil, created_at: at( 2024, 5 ) )
    Post.make!( parent: User.make!, published_at: at( 2024, 4 ) )
    get :blog_archive, params: { year: 2024 }
    expect( response ).to render_template( :blog_archive )
    months = html.css( ".blog-archive__month" )
    expect( months.map {| m | m.at_css( "h2" ).text.strip } ).to eq ["June 2024", "March 2024"]
    expect( months[0].css( ".post-card" ).map {| a | a["href"] } ).
      to eq [site_post_path( june_late ), site_post_path( june_early )]
    expect( months[1].css( ".post-card" ).map {| a | a["href"] } ).to eq [site_post_path( march )]
    expect( html.css( ".post-card.post-card--list" ).size ).to eq 3
    expect( html.at_css( ".post-list-count" ).text.strip ).to eq "3 posts"
  end

  it "leaves out spam" do
    Post.make!( parent: site, published_at: at( 2024, 6 ) )
    spam = Post.make!( parent: site, published_at: at( 2024, 7 ) )
    Flag.make!( flaggable: spam, flag: Flag::SPAM )
    get :blog_archive, params: { year: 2024 }
    expect( card_hrefs ).not_to include site_post_path( spam )
  end

  it "links a chip to each year with posts, newest first, and marks the current one" do
    [2021, 2024, 2023].each {| year | Post.make!( parent: site, published_at: at( year, 6 ) ) }
    get :blog_archive, params: { year: 2023 }
    chips = html.css( ".post-list-chips a" )
    expect( chips.map {| a | a.text.strip } ).to eq %w(2024 2023 2021)
    expect( chips.map {| a | a["href"] } ).
      to eq( [2024, 2023, 2021].map {| y | archives_by_year_site_posts_path( y ) } )
    expect( html.css( ".post-list-chips a[aria-current='page']" ).map {| a | a.text.strip } ).to eq ["2023"]
  end

  it "shows the back link and the title" do
    Post.make!( parent: site, published_at: at( 2024, 6 ) )
    get :blog_archive, params: { year: 2024 }
    expect( html.at_css( "a.post-article__back[href$='#{site_posts_path}']" ) ).not_to be_nil
    expect( html.at_css( "h1" ).text.strip ).to eq "Blog archive"
    expect( html.at_css( "title" ).text ).to include "Blog archive 2024"
  end

  it "is not found for a year without posts" do
    Post.make!( parent: site, published_at: at( 2024, 6 ) )
    get :blog_archive, params: { year: 2019 }
    expect( response ).to have_http_status :not_found
  end

  it "says there are no posts yet on a blog without posts" do
    get :blog_archive, params: { year: Time.now.year }
    expect( response ).to be_successful
    expect( html.at_css( ".post-list-empty" ).text.strip ).to eq I18n.t( :no_post_yet )
    expect( html.css( ".blog-archive__month" ) ).to be_empty
  end
end

describe PostsController, "blog category" do
  render_views
  let( :site ) { Site.default }
  let( :category ) { BlogCategory.make!( site: site, label: "Behind the Observation" ) }

  before { Flipper.enable( :blog_v2 ) }

  def html
    Nokogiri::HTML( response.body )
  end

  def card_hrefs
    html.css( "#BlogPostList .post-card" ).map {| a | a["href"] }
  end

  def show_category( slug, params = {} )
    get :blog_category, params: { slug: slug }.merge( params )
  end

  describe "on a later page" do
    let!( :posts ) do
      Array.new( 10 ) {| i | Post.make!( parent: site, published_at: i.hours.ago, blog_category: category ) }
    end

    it "renders only that page without JS" do
      show_category category.slug, page: 2
      expect( card_hrefs ).to eq [site_post_path( posts.last )]
    end

    it "seeds the React list with every page up to it" do
      show_category category.slug, page: 2
      payload = assigns( :blog_payload )
      expect( payload[:posts].map {| p | p["id"] } ).to eq posts.map( &:id )
      expect( payload ).to include( page: 2, totalEntries: 10 )
    end

    it "seeds at most BLOG_MAX_SEEDED_PAGES pages" do
      stub_const( "PostsController::BLOG_MAX_SEEDED_PAGES", 1 )
      show_category category.slug, page: 2
      payload = assigns( :blog_payload )
      expect( payload[:posts].map {| p | p["id"] } ).to eq posts.first( 9 ).map( &:id )
      expect( payload ).to include( page: 1 )
    end
  end

  describe "layout cookie" do
    before { Post.make!( parent: site, published_at: 1.hour.ago, blog_category: category ) }

    it "renders the remembered layout" do
      cookies[:blog_post_list_layout] = "list"
      show_category category.slug
      expect( assigns( :blog_payload ) ).to include( defaultLayout: "list" )
      expect( html.at_css( "#BlogPostList .post-list.post-list--list .post-card--list" ) ).not_to be_nil
    end

    it "defaults to grid" do
      show_category category.slug
      expect( assigns( :blog_payload ) ).to include( defaultLayout: "grid" )
      expect( html.at_css( "#BlogPostList .post-list.post-list--grid" ) ).not_to be_nil
      expect( html.at_css( ".post-card--list" ) ).to be_nil
    end
  end

  it "is not found without blog_v2" do
    Flipper.disable( :blog_v2 )
    show_category category.slug
    expect( response ).to have_http_status :not_found
  end

  it "lists only that category's published posts, newest first" do
    older = Post.make!( parent: site, published_at: 2.hours.ago, blog_category: category )
    newer = Post.make!( parent: site, published_at: 1.hour.ago, blog_category: category )
    Post.make!( parent: site, published_at: 1.hour.ago )
    Post.make!( parent: site, published_at: nil, blog_category: category )
    show_category category.slug
    expect( response ).to render_template( :blog_category )
    expect( card_hrefs ).to eq [site_post_path( newer ), site_post_path( older )]
    expect( html.at_css( ".post-list-count" ).text.strip ).to eq "2 posts"
  end

  it "leaves out spam" do
    spam = Post.make!( parent: site, published_at: 1.hour.ago, blog_category: category )
    Flag.make!( flaggable: spam, flag: Flag::SPAM )
    show_category category.slug
    expect( card_hrefs ).to be_empty
  end

  it "shows the back link, the category title and the archive link" do
    Post.make!( parent: site, published_at: 1.hour.ago, blog_category: category )
    show_category category.slug
    expect( html.at_css( "a.post-article__back[href$='#{site_posts_path}']" ) ).not_to be_nil
    expect( html.at_css( "h1" ).text.strip ).to eq "Behind the Observation"
    expect( html.at_css( "title" ).text ).to include "Behind the Observation"
    expect( html.at_css( "a[href$='#{archives_site_posts_path}']" ) ).not_to be_nil
  end

  it "links each category chip and marks the current one" do
    other = BlogCategory.make!( site: site, label: "Identifier Profiles" )
    Post.make!( parent: site, published_at: 1.hour.ago, blog_category: category )
    Post.make!( parent: site, published_at: 1.hour.ago, blog_category: other )
    show_category category.slug
    chips = html.css( ".post-list-chips a" )
    expect( chips.map {| a | a["href"] } ).to eq [
      category_site_posts_path( "all" ),
      category_site_posts_path( category.slug ),
      category_site_posts_path( other.slug )
    ]
    expect( html.css( ".post-list-chips a[aria-current='page']" ).map {| a | a.text.strip } ).
      to eq ["Behind the Observation"]
  end

  it "seeds the post list with the category" do
    Post.make!( parent: site, published_at: 1.hour.ago, blog_category: category )
    show_category category.slug
    payload = assigns( :blog_payload )
    expect( payload ).to include(
      category: category.slug,
      syncUrl: "category",
      showLayoutToggle: true,
      showCount: true,
      title: "Behind the Observation",
      page: 1,
      totalEntries: 1
    )
    expect( payload[:posts].first ).not_to have_key( "body" )
    expect( payload[:categories].map {| c | c["slug"] } ).to eq [category.slug]
  end

  describe "all" do
    it "lists every blog post with the All posts title" do
      in_category = Post.make!( parent: site, published_at: 2.hours.ago, blog_category: category )
      uncategorized = Post.make!( parent: site, published_at: 1.hour.ago )
      Post.make!( parent: User.make!, published_at: 1.hour.ago )
      show_category "all"
      expect( card_hrefs ).to eq [site_post_path( uncategorized ), site_post_path( in_category )]
      expect( html.at_css( "h1" ).text.strip ).to eq "All posts"
      expect( html.at_css( ".post-list-chips a[aria-current='page']" ).text.strip ).to eq "All"
    end
  end

  it "redirects an old slug to the current one" do
    old_slug = category.slug
    category.update!( label: "Behind the Lens" )
    expect( category.reload.slug ).not_to eq old_slug
    show_category old_slug, page: 2
    expect( response ).to have_http_status :moved_permanently
    expect( response ).to redirect_to category_site_posts_path( category.slug, page: 2 )
  end

  it "redirects an old slug without adding a page" do
    old_slug = category.slug
    category.update!( label: "Behind the Lens" )
    show_category old_slug
    expect( response ).to redirect_to category_site_posts_path( category.slug )
  end

  it "is not found for an unknown slug" do
    show_category "no-such-category"
    expect( response ).to have_http_status :not_found
  end

  it "is not found for another site's category" do
    other_site = Site.make!
    other = BlogCategory.make!( site: other_site, label: "Elsewhere" )
    show_category other.slug
    expect( response ).to have_http_status :not_found
  end

  describe "paging" do
    before do
      10.times {| i | Post.make!( parent: site, published_at: i.hours.ago, blog_category: category ) }
    end

    it "shows 9 posts and a next page link" do
      show_category category.slug
      expect( card_hrefs.size ).to eq 9
      expect( html.at_css( ".post-list-count" ).text.strip ).to eq "10 posts"
      expect( html.at_css( "a[href$='#{category_site_posts_path( category.slug, page: 2 )}']" ) ).not_to be_nil
    end

    it "shows the rest on page 2 without a next page link" do
      show_category category.slug, page: 2
      expect( card_hrefs.size ).to eq 1
      expect( html.at_css( "a[href*='page=3']" ) ).to be_nil
      expect( assigns( :blog_payload )[:page] ).to eq 2
    end
  end
end
