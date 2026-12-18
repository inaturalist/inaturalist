# frozen_string_literal: true

class PostsController < ApplicationController
  before_action :doorkeeper_authorize!, only: %i[for_project_user for_user], if: -> { authenticate_with_oauth? }
  before_action :authenticate_user!,
    except: %i[index show browse for_user archives search blog_search blog_category blog_archive],
    unless: -> { authenticated_with_oauth? }
  load_only = %i[show edit update destroy]
  before_action :load_post, only: load_only
  blocks_spam only: load_only, instance: :post
  check_spam only: %i[create update], instance: :post
  before_action :load_parent, except: %i[browse for_project_user for_user]
  before_action :load_new_post, only: %i[new create]
  before_action :owner_required, only: %i[create edit update destroy]

  prepend_around_action :enable_replica, only: [:index, :show]

  # Might want to try this if /journal becomes a problem.
  # caches_action :browse,
  #   expires_in: 15.minutes,
  #   cache_path: Proc.new {|c|
  #     c.send( journals_url, locale: I18n.locale, from: c.params[:from] )
  #   },
  #   if: Proc.new {|c|
  #     (c.params.keys - %w(action controller format)).blank?
  #   }

  layout "bootstrap"

  BLOG_PER_PAGE = 9
  BLOG_MAX_SEEDED_PAGES = 10

  def index
    scope = @parent.is_a?( User ) ? @parent.journal_posts : @parent.posts
    return if @parent.is_a?( User ) && block_if_spammer( @parent )

    return if !@parent.is_a?( Site ) && block_if_spam( @parent )

    per_page = params[:per_page].to_i
    per_page = 10 if per_page <= 0
    per_page = 200 if per_page > 200
    @posts = scope.not_flagged_as_spam.published
    if ActiveModel::Type::Boolean.new.cast( params[:mobile_featured] )
      @posts = @posts.mobile_featured
    end
    @posts = @posts.order( "published_at DESC" ).page( params[:page] ).per_page( per_page )
    if @parent.is_a?( Site )
      @posts = @posts.includes( :blog_category, :cover_image ).preload( :parent )
      if request.format.json? && params[:category].present? && params[:category] != "all"
        @posts = @posts.in_category( params[:category] )
      end
      if request.format.json? && params[:exclude].present?
        @posts = @posts.where.not( id: params[:exclude].to_s.split( "," ) )
      end
      # PostSearch can't filter by category, exclude or mobile_featured, so those are dropped here
      @posts = blog_post_search( per_page ) if request.format.json? && blog_searching?
    end

    # Grab the monthly counts of all posts to show archives
    get_archives

    if @parent == current_user || ( @parent.respond_to?( :editable_by? ) && @parent.editable_by?( current_user ) )
      @drafts = scope.unpublished.order( "created_at DESC" )
    end

    pagination_headers_for( @posts )

    respond_to do | format |
      format.html do
        render_blog_index if @parent.is_a?( Site ) && FeatureFlagging.enabled?( :blog_v2, current_user )
      end
      format.atom
      format.json do
        Post.preload_associations( @posts, Post::POSTS_JSON_PRELOADS )
        render json: posts_json( @posts, skip_body: params[:skip_body].yesish? )
      end
    end
  end

  def show
    case @post.parent_type
    when "User" && params[:login].blank?
      redirect_to journal_post_path( @parent.login, @post )
      return
    when "Project" && params[:project_id].blank?
      redirect_to project_journal_post_path( @parent, @post )
      return
    when "Site" && ( params[:project_id] || params[:login] )
      redirect_to site_post_path( @post )
      return
    end

    if params[:login] && @parent.is_a?( Project )
      redirect_to project_journal_post_path( @parent, @post )
      return
    end

    if params[:project_id] && @parent.is_a?( User )
      redirect_to journal_post_path( @parent.login, @post )
      return
    end

    unless @post.published_at
      return render_404 if !logged_in? || @post.user_id != current_user.id

      flash[:notice] ||= "Preview"
    end

    respond_to do | format |
      format.html do
        user_viewed_updates_for( @post ) if logged_in?
        @observations = @post.observations.order_by( "observed_on" )
        @shareable_image_url = helpers.image_url( @post.cover_image.file.url( :large ) ) if @post.cover_image
        @shareable_image_url ||= @post.body[/img.+?src=["'](.+?)["']/, 1] if @post.body
        @shareable_image_url ||= case @post.parent_type
        when "Project"
          helpers.image_url( @post.parent.icon.url( :original ) )
        when "User"
          helpers.image_url( @post.user.icon.url( :original ) )
        when "Site"
          helpers.image_url( @post.parent.logo_square.url )
        end
        @shareable_description = helpers.shareable_description( @post.body ) if @post.body
        @responsive = true
        if @post.parent_type == "Site" && FeatureFlagging.enabled?( :blog_v2, current_user )
          @no_bootstrap = true
          # TODO: Use ES to find other recommended posts
          @other_posts = @post.parent.posts.published.where.not( id: @post.id ).
            order( published_at: :desc ).limit( 3 ).includes( :blog_category, :cover_image )
          render :show_blog
        else
          @next = @post.parent.journal_posts.published.where( "published_at > ?",
            @post.published_at || @post.updated_at ).order( "published_at ASC" ).first
          @prev = @post.parent.journal_posts.published.where( "published_at < ?",
            @post.published_at || @post.updated_at ).order( "published_at DESC" ).first
        end
      end
      format.json { render json: posts_json( [@post] ).first }
    end
  end

  def new
    # New blog posts are written as HTML (images panel snippets, Claude)
    if @post.parent.is_a?( Site ) && @post.parent.blog_v2? && params.dig( :post, :preferred_formatting ).blank?
      @post.preferred_formatting = Post::FORMATTING_NONE
    end
    return unless ( @list = List.find_by_id( params[:list_id] ) )

    @listed_taxa = @list.listed_taxa.includes( :taxon ).limit( 500 )
    @listed_taxa.each do | lt |
      @post.trip_taxa.build( taxon: lt.taxon )
    end
  end

  def create
    @post.parent ||= current_user
    @display_user = current_user
    @post.published_at = Time.now if params[:commit] == t( :publish )
    if params[:observations]
      @post.observations << Observation.by( current_user ).find( params[:observations] )
    end
    @post.editor = current_user
    if @post.save
      respond_to do | format |
        format.html do
          if @post.published_at
            flash[:notice] = t( :post_published )
            redirect_to path_for_post( @post )
          else
            flash[:notice] = t( :draft_saved )
            redirect_to edit_path_for_post( @post )
          end
        end
        format.json do
          render json: @post
        end
      end
    else
      respond_to do | format |
        format.html { render action: :new }
        format.json { render status: :unprocessable_entity, json: { errors: @post.errors } }
      end
    end
  end

  def edit
    @preview = params[:preview]
  end

  def update
    @post.published_at = Time.now if params[:commit] == t( :publish )
    @post.published_at = nil if params[:commit] == t( :unpublish )
    if params[:observations]
      params[:observations] = params[:observations].map( &:to_i )
      params[:observations] = ( ( params[:observations] & @post.observation_ids ) + params[:observations] ).uniq
      @observations = Observation.by( current_user ).where( id: params[:observations] )
    end
    if params[:commit] == t( :preview )
      @post.attributes = params[:post]
      @preview = @post
      @observations ||= @post.observations.includes( :taxon, :photos )
      return render( action: "edit" )
    end

    # This will actually perform the updates / deletions, so it needs to
    # happen after preview rendering
    if @observations
      @post.observations = @observations
    else
      @post.observations.clear
    end

    @post.editor = current_user
    if @post.update( params[@post.class.name.underscore.to_sym] )
      respond_to do | format |
        format.html do
          if @post.published_at
            flash[:notice] = t( :post_published )
            redirect_to path_for_post( @post )
          else
            flash[:notice] = t( :draft_saved )
            redirect_to edit_path_for_post( @post )
          end
        end
        format.json do
          render json: @post
        end
      end
    else
      respond_to do | format |
        format.html { render action: :edit }
        format.json { render status: :unprocessable_entity, json: { errors: @post.errors } }
      end
    end
  end

  def destroy
    @post.destroy
    respond_to do | format |
      format.html do
        flash[:notice] = t( :journal_post_deleted )
        redirect_to parent_path_for_post( @post )
      end
      format.json { head :no_content }
    end
  end

  def archives
    if @parent.is_a?( Site ) && params[:year].blank? && FeatureFlagging.enabled?( :blog_v2, current_user )
      get_archives
      return redirect_to archives_by_year_site_posts_path( @archives.dig( 0, 0 ) || Time.now.year )
    end

    @target_date = begin
      Date.parse( "#{params[:year]}-#{params[:month]}-01" )
    rescue Date::Error
      flash[:notice] = t :invalid_date
      return redirect_back_or_default posts_url
    end
    @posts = @parent.posts.
      where( ["published_at >= ? AND published_at < ?", @target_date, @target_date + 1.month] ).
      paginate( page: params[:page] || 1, per_page: 10 )
    get_archives
  end

  def search
    @posts = if FeatureFlagging.enabled?( :blog_v2_search, current_user )
      PostSearch.new(
        q: params[:q],
        parent_type: @parent.class.polymorphic_name,
        parent_id: @parent.id,
        page: params[:page],
        per_page: limited_per_page
      ).results
    else
      Post.not_flagged_as_spam.
        published.dbsearch( @parent, params[:q] ).
        page( params[:page] ).per_page( limited_per_page )
    end
    pagination_headers_for @posts
    respond_to do | format |
      format.html
      format.json { render json: @posts }
    end
  end

  def blog_search
    return render_404 unless FeatureFlagging.enabled?( :blog_v2, current_user )

    @responsive = true
    @no_bootstrap = true
    @q = params[:q].to_s.strip
    @tag = params[:tag].to_s.strip
    @posts = blog_searching? ? blog_post_search( BLOG_PER_PAGE ) : WillPaginate::Collection.new( 1, BLOG_PER_PAGE, 0 )
    @blog_categories = blog_categories
    @layout = blog_layout( "list" )
    @blog_payload = {
      **blog_posts_through_page( @posts ) {| per_page | blog_post_search( per_page, 1 ) },
      totalEntries: @posts.total_entries,
      perPage: BLOG_PER_PAGE,
      q: @q,
      tag: @tag.presence,
      browseCategories: @blog_categories.as_json( only: [:id, :label, :slug] ),
      syncUrl: "search",
      showLayoutToggle: true,
      defaultLayout: @layout,
      showSearch: true,
      showCount: true,
      title: t( "views.posts.blog_search.title" )
    }
  end

  def blog_archive
    return render_404 unless FeatureFlagging.enabled?( :blog_v2, current_user )

    get_archives
    @years = @archives.map( &:first ).uniq
    @year = params[:year].to_i
    year_start = Time.zone.local( @year )
    @posts = @parent.posts.not_flagged_as_spam.published.
      where( published_at: year_start...year_start.next_year ).
      order( published_at: :desc ).
      includes( :blog_category, :cover_image ).preload( :parent )
    return render_404 if @posts.empty? && @years.any?

    @months = @posts.group_by {| post | post.published_at.beginning_of_month }
    @responsive = true
    @no_bootstrap = true
  end

  def blog_category
    return render_404 unless FeatureFlagging.enabled?( :blog_v2, current_user )

    unless params[:slug] == "all"
      return render_404 unless ( @category = find_blog_category( params[:slug] ) )

      if @category.slug != params[:slug]
        return redirect_to category_site_posts_path( @category.slug, page: params[:page].presence ),
          status: :moved_permanently
      end
    end

    @responsive = true
    @no_bootstrap = true
    @title = @category&.label || t( "views.posts.blog_category.all_posts" )
    posts = @parent.posts.not_flagged_as_spam.published
    posts = posts.in_category( @category.slug ) if @category
    posts = posts.order( published_at: :desc )
    @posts = posts.page( params[:page] ).per_page( BLOG_PER_PAGE )
    Post.preload_associations( @posts, Post::POSTS_JSON_PRELOADS )
    @blog_categories = blog_categories
    @layout = blog_layout( "grid" )
    @blog_payload = {
      **blog_posts_through_page( @posts ) {| per_page | posts.preload( Post::POSTS_JSON_PRELOADS ).limit( per_page ) },
      categories: @blog_categories.as_json( only: [:id, :label, :slug] ),
      category: params[:slug],
      totalEntries: @posts.total_entries,
      perPage: BLOG_PER_PAGE,
      syncUrl: "category",
      showLayoutToggle: true,
      defaultLayout: @layout,
      showCount: true,
      title: @title
    }
  end

  def browse
    @posts = Post.not_flagged_as_spam.published.page( params[:page] || 1 ).order( "published_at DESC" )
    @posts = @posts.where( "posts.id < ?", params[:from] ) unless params[:from].blank?
    respond_to do | format |
      format.html
    end
  end

  def for_project_user
    for_user
  end

  def for_user
    site_id = current_user.site_id if logged_in?
    site_id ||= @site.id
    from_sql = "posts"
    where_sql = "(posts.parent_type = 'Site' AND posts.parent_id = #{site_id})"
    if logged_in?
      from_sql += " LEFT OUTER JOIN project_users pu ON pu.user_id = #{current_user.id}"
      where_sql += " OR (pu.project_id = posts.parent_id AND posts.parent_type = 'Project')"
    end
    posts_sql = <<-SQL
      SELECT DISTINCT ON (posts.id) posts.*
      FROM #{from_sql}
      WHERE #{where_sql}
    SQL
    @posts = Post.not_flagged_as_spam.published.
      from( "(#{posts_sql}) AS posts" ).
      order( "published_at DESC" ).
      page( params[:page] || 1 ).
      per_page( limited_per_page )
    if !params[:newer_than].blank? && ( newer_than_post = Post.find_by_id( params[:newer_than] ) )
      @posts = @posts.where( "posts.published_at > ?", newer_than_post.published_at )
    end
    if !params[:older_than].blank? && ( older_than_post = Post.find_by_id( params[:older_than] ) )
      @posts = @posts.where( "posts.published_at < ?", older_than_post.published_at )
    end
    pagination_headers_for( @posts )
    Post.preload_associations( @posts, Post::POSTS_JSON_PRELOADS )
    # TODO: Rails 5 - pleary 06/30/21: I removed :site_name_short from methods as Rails 5 throws
    # an error for missing methods. We should only use methods shared by all post parent classes
    respond_to do | format |
      format.json do
        render json: posts_json( @posts )
      end
    end
  end

  private

  def render_blog_index
    @responsive = true
    @no_bootstrap = true
    blog_posts = @parent.posts.not_flagged_as_spam.published.includes( :blog_category, :cover_image ).preload( :parent )
    featured = blog_posts.featured.limit( 3 ).to_a
    not_featured = blog_posts.where.not( id: featured ).order( published_at: :desc ).limit( 3 - featured.size )
    top_posts = featured + not_featured
    @hero = top_posts.first
    @side_posts = top_posts.drop( 1 )
    exclude = [@hero, *@side_posts].compact.map( &:id )
    @posts = @posts.where.not( id: exclude ).page( 1 ).per_page( BLOG_PER_PAGE )
    @blog_categories = blog_categories
    Post.preload_associations( @posts, Post::POSTS_JSON_PRELOADS )
    @blog_payload = {
      posts: posts_json( @posts, skip_body: true ),
      categories: @blog_categories.as_json( only: [:id, :label, :slug] ),
      totalEntries: @posts.total_entries,
      exclude: exclude.join( "," ),
      perPage: @posts.per_page
    }
    render :blog_index
  end

  def blog_layout( default )
    %w(grid list).include?( cookies[:blog_post_list_layout] ) ? cookies[:blog_post_list_layout] : default
  end

  def blog_categories
    @parent.blog_categories.
      where( id: @parent.posts.not_flagged_as_spam.published.select( :blog_category_id ) ).
      order( :position, :label )
  end

  def find_blog_category( slug )
    @site.blog_categories.friendly.find( slug )
  rescue ActiveRecord::RecordNotFound
    nil
  end

  def blog_searching?
    params[:q].present? || params[:tag].present?
  end

  def blog_post_search( per_page, page = params[:page] )
    PostSearch.new(
      q: params[:q],
      tags: params[:tag],
      parent_type: "Site",
      parent_id: @parent.id,
      page: page,
      per_page: per_page
    ).results
  end

  def blog_posts_through_page( posts )
    pages = [posts.current_page, BLOG_MAX_SEEDED_PAGES].min
    seeded = ( posts.current_page == 1 ) ? posts : yield( BLOG_PER_PAGE * pages )
    { posts: posts_json( seeded, skip_body: true ), page: pages }
  end

  # Lists should preload Post::POSTS_JSON_PRELOADS first
  def posts_json( posts, skip_body: false )
    posts_by_id = posts.index_by( &:id )
    # acts-as-taggable-on makes tag_list an attribute, which as_json would load
    # with 2 queries per post; it's rebuilt from the preloaded tags below
    posts.as_json( except: skip_body ? [:tag_list, :body] : [:tag_list], include: {
      user: {
        only: [:id, :login],
        methods: [:user_icon_url, :medium_user_icon_url]
      },
      parent: {
        only: [:id, :title, :name],
        methods: [:icon_url]
      },
      blog_category: { only: [:id, :label, :slug] }
    } ).each do | post_json |
      ar_post = posts_by_id[post_json["id"].to_i]
      post_json["cover_image"] = ar_post.cover_image&.cover_json
      post_json["cover_image_url"] = ar_post.cover_image&.file&.url( :large )
      post_json["cover_image_alt"] = ar_post.cover_image&.alt
      post_json["fallback_image_url"] = ar_post.fallback_cover_url
      post_json["tag_list"] = ar_post.tags.map( &:name )
      post_json["link"] = post_link( ar_post )
      post_json["path"] = site_post_path( ar_post ) if ar_post.parent_type == "Site"
      next if skip_body

      post_json["body"] = helpers.formatted_user_text(
        post_json["body"],
        scrubber: PostScrubber.new(
          tags: Post::ALLOWED_TAGS,
          attributes: Post::ALLOWED_ATTRIBUTES
        ),
        skip_simple_format: ( ar_post.preferred_formatting == Post::FORMATTING_NONE )
      )
    end
  end

  def post_link( post )
    base = ( post.parent.is_a?( Site ) && post.parent.url.presence ) || root_url
    UrlHelper.uri_join( base, path_for_post( post ) )
  end

  def get_archives( _options = {} )
    scope = @parent.is_a?( User ) ? @parent.journal_posts : @parent.posts
    @archives = scope.published.group( "TO_CHAR(published_at, 'YYYY MM Month')" ).count
    @archives = @archives.to_a.sort_by( &:first ).reverse.map do | month_str, count |
      [month_str.split, count].flatten
    end
  end

  def load_parent
    if params[:login]
      @display_user = User.find_by_login( params[:login] )
      @parent = @display_user
    elsif params[:project_id]
      @display_project = Project.find( params[:project_id] )
      @parent = @display_project
    end
    if @post
      @display_user ||= @post.user if @post
      @parent ||= @post.parent if @post
    elsif logged_in? && current_user.login == params[:login]
      @display_user ||= current_user
      @parent ||= current_user
    elsif params[:post] && params[:post][:parent_type] && params[:post][:parent_id]
      parent_type = params[:post][:parent_type].constantize
      @parent = parent_type.find_by_id params[:post][:parent_id] if parent_type.include? HasJournal
    else
      @parent ||= @site
    end
    return render_404 if @parent.blank?

    @selected_user = @display_user if @parent.is_a? User
    true
  end

  def load_new_post
    @post = Post.new( params[:post] )
    @post.parent ||= @parent
    @post.user ||= current_user
    true
  end

  def load_post
    @post = Post.find_by_id( params[:id] )
    render_404 and return unless @post

    if request.fullpath =~ %r{/trips}
      @post.becomes( Trip )
    end
    true
  end

  def owner_required
    return true if logged_in? && @post&.persisted? && @post&.user&.id == current_user.id
    if @parent.journal_owned_by?( current_user ) && ( @post.blank? || @post.parent == @parent )
      return true
    end

    flash[:error] = t( :you_dont_have_permission_to_do_that )
    redirect_to @parent.journal_path
    false
  end

  def path_for_post( post )
    if post.parent.is_a? Project
      project_journal_post_path( post.parent.slug, post )
    elsif post.parent.is_a? Site
      site_post_path( post )
    elsif post.is_a? Trip
      trip_path( post )
    else
      journal_post_path( post.user.login, post )
    end
  end

  def parent_path_for_post( post )
    case post.parent_type
    when "Project"
      project_journal_path( post.parent.slug )
    when "User"
      journal_by_login_path( post.user.login )
    else
      site_posts_path
    end
  end

  def edit_path_for_post( post )
    if post.parent.is_a? Project
      edit_project_journal_post_path( post.parent.slug, post )
    elsif post.is_a? Trip
      edit_trip_path( post )
    elsif post.parent.is_a? Site
      edit_site_post_path( post )
    else
      edit_journal_post_path( post.user.login, post )
    end
  end
end
