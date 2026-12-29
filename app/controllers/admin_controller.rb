# frozen_string_literal: true

#
# A collection of tools useful for administrators.
#
class AdminController < ApplicationController
  before_action :authenticate_user!
  before_action :admin_required
  before_action :return_here, only: [:stats, :index, :user_content, :user_detail]

  prepend_around_action :enable_replica, only: [:queries]

  layout "application"

  def index
    render layout: "admin"
  end

  def users
    @q_login = params[:q_login].try( :strip )
    @q_name = params[:q_name].try( :strip )
    @q_email = params[:q_email].try( :strip )
    @q_ip = params[:q_ip].try( :strip )
    must = []
    must << { wildcard: { login_exact: { value: "#{@q_login.downcase}*" } } } unless @q_login.blank?
    must << { wildcard: { email: { value: "#{@q_email.downcase}*" } } } unless @q_email.blank?
    must << { wildcard: { last_ip: { value: "#{@q_ip.downcase}*" } } } unless @q_ip.blank?
    must << { match: { name_autocomplete: { query: @q_name.downcase, operator: "and" } } } unless @q_name.blank?
    search_result = User.elastic_search(
      filters: [
        bool: {
          must: must
        }
      ],
      sort: {
        created_at: :desc
      }
    ).page( params[:page] )
    @users = User.result_to_will_paginate_collection( search_result )
    @comment_counts_by_user_id = Comment.where( user_id: @users ).group( :user_id ).count
    respond_to do | format |
      format.html { render layout: "admin" }
    end
  end

  def user_detail
    @display_user = User.find_by_id( params[:id].to_i )
    @display_user ||= User.find_by_login( params[:id] )
    @display_user ||= User.find_by_email( params[:id].downcase ) unless params[:id].blank?
    if @display_user
      @observations = Observation.page_of_results( user_id: @display_user.id )
      geoip_response = INatAPIService.geoip_lookup( { ip: @display_user.last_ip, fields: "all" }, v2: true )
      geoip_result = geoip_response&.results&.first
      if geoip_result && !geoip_result["country"].blank?
        @geoip_location = [
          geoip_result["city"],
          geoip_result["region"],
          geoip_result["country"]
        ].join( ", " )
        if geoip_result["ll"]
          @geoip_latitude, @geoip_longitude = geoip_result["ll"]
        end
      end
      @email_suppressions = [
        @display_user.email_suppressions.to_a, EmailSuppression.where( email: @display_user.email ).to_a
      ].flatten.compact.uniq
    end

    respond_to do | format |
      format.html do
        unless @display_user
          return redirect_back_or_default( users_admin_path )
        end

        render layout: "admin"
      end
    end
  end

  def deleted_users
    @deleted_users = DeletedUser.order( "id desc" ).page( params[:page] ).per_page( 100 )
    @q = params[:q]
    @deleted_users = @deleted_users.where(
      "login ILIKE ? OR email ILIKE ?", "%#{@q}%", "%#{@q}%"
    )
    respond_to do | format |
      format.html { render layout: "admin" }
    end
  end

  def build_test_users
    @build_test_user_enabled = build_test_user_enabled?
    @test_group_name = BuildTestUser::TEST_GROUP_NAME
    @test_group_users = User.
      where( "test_groups LIKE ?", "%#{@test_group_name}%" ).
      order( "id desc" ).
      limit( 200 )
    @form_defaults = {
      login: params[:login],
      observations_count: params[:observations_count],
      identifications_for_others_count: params[:identifications_for_others_count]
    }
    render layout: "admin"
  end

  def build_test_user
    unless build_test_user_enabled?
      flash[:error] = "Test user creation is disabled by configuration"
      return redirect_back_or_default( build_test_users_admin_path )
    end

    login = params[:build_test_login].to_s.strip
    password = params[:build_test_password].to_s
    observations_count = [params[:observations_count].to_i, 0].max
    identifications_for_others_count = [params[:identifications_for_others_count].to_i, 0].max

    if login.blank? || password.blank?
      flash[:error] = "Login and password are required"
      return redirect_back_or_default( build_test_users_admin_path )
    end

    BuildTestUser.update_progress( login, status: "queued", progress: 0 )
    BuildTestUser.delay(
      priority: INTEGRITY_PRIORITY,
      queue: "slow"
    ).build_user(
      {
        login: login,
        password: password,
        observations_count: observations_count,
        identifications_for_others_count: identifications_for_others_count
      }
    )
    flash[:notice] = "Build test user job queued for #{login}"
    redirect_to build_test_users_admin_path
  end

  def build_test_user_progress
    login = params[:login].to_s.strip
    progress = login.present? ? BuildTestUser.progress( login ) : nil
    progress ||= { status: "not_found" }
    render json: progress
  end

  def build_test_user_progress_log
    @progress_log = BuildTestUser.progress_log
    render layout: "admin"
  end

  def build_test_user_updates
    unless build_test_user_enabled?
      flash[:error] = "Test user updates are disabled by configuration"
      return redirect_back_or_default( build_test_users_admin_path )
    end

    target_user_login = params[:target_user_login].to_s.strip
    target_user = User.where( "lower(login) = ?", target_user_login.downcase ).first unless target_user_login.blank?
    update_action = params[:update_action].to_s
    count = [params[:count].to_i, 0].max
    result = BuildTestUser.apply_updates(
      target_user_id: target_user&.id,
      update_action: update_action,
      count: count
    )
    flash[result.success ? :notice : :error] = result.message
    redirect_to build_test_users_admin_path
  end

  def user_content
    return unless load_user_content_info

    @page = params[:page]
    high_volume_reflections = %w(
      annotations
      comments
      deleted_observations
      deleted_photos
      deleted_sounds
      identifications
      observation_field_values
      photos
      project_observations
      sounds
      subscriptions
      update_actions
      update_subscriptions
      votes
    )
    if @display_user.observations_count > 50_000 && high_volume_reflections.include?( @reflection_name )
      flash.now[:notice] = "Sorting disabled b/c this user has a lot of content"
    else
      @order = params[:order]
      @order = "desc" unless %w(asc desc).include?( @order )
      @order_by = params[:order_by]
      @order_by = "created_at" unless %w(created_at updated_at).include?( @order_by )
    end
    @records = begin
      if @reflection_name == "observations"
        search_params = Observation.get_search_params(
          page: @page,
          per_page: 200,
          order: @order,
          order_by: @order_by,
          user_id: @display_user.id
        )
        Observation.page_of_results( search_params, track_total_hits: true )
      else
        scope = @display_user.
          send( @reflection_name ).
          page( params[:page] || 1 ).
          limit( 200 )
        scope = scope.order( @order_by => @order ) if @order_by
        scope
      end
    rescue StandardError
      []
    end

    render layout: "bootstrap"
  end

  def update_user
    unless ( user = User.find_by_id( params[:id] ) )
      flash[:error] = "User doesn't exist"
      redirect_back_or_default( curate_users_path )
    end
    if params[:reset_name]
      @moderator_action = ModeratorAction.new(
        user: current_user,
        resource: user,
        action: ModeratorAction::RENAME,
        reason: "Inappropriate username: #{user.login} was renamed"
      )
      if @moderator_action.save
        flash[:notice] = "Username successfully renamed"
      else
        flash[:error] = "Failed to rename username: #{@moderator_action.errors.full_messages.to_sentence}"
      end
    end
    if params[:icon_delete]
      user.icon = nil
      user.icon_url = nil
    end
    user.hide_content!( confirmed_by: current_user ) if params[:hide_content]
    if params[:confirm]
      user.confirm
    elsif params[:reset_confirmation]
      User.where( id: user.id ).update_all(
        confirmation_token: nil,
        confirmation_sent_at: nil,
        confirmed_at: nil,
        unconfirmed_email: nil
      )
    end
    if params[:user]
      user.update( params[:user] )
    else
      user.save
    end
    if user.valid?
      flash[:notice] = "Updated attributes for #{user.login}"
    else
      flash[:error] = "Failed to update attributes for #{user.login}: #{user.errors.full_messages.to_sentence}"
    end
    redirect_back_or_default( curate_users_path( user_id: user.id ) )
  end

  def grant_user_privilege
    @up = UserPrivilege.new( user_id: params[:user_id], privilege: params[:privilege] )
    unless @up.save
      flash[:error] = "Failed to grant privilege: #{@up.errors.full_messages.to_sentence}"
    end
    redirect_to user_detail_admin_path( id: params[:user_id] )
  end

  def revoke_user_privilege
    @up = UserPrivilege.where( user_id: params[:user_id], privilege: params[:privilege] ).first
    unless @up
      flash[:error] = "User #{params[:user_id]} doesn't have the #{params[:privilege]} privilege"
      return redirect_to user_detail_admin_path( id: params[:user_id] )
    end
    @up.revoke!( revoke_user: current_user, revoke_reason: params[:reason] )
    flash[:notice] = "Revoked #{params[:privilege]} privilege for user #{@up.user.login}"
    redirect_to user_detail_admin_path( id: params[:user_id] )
  end

  def restore_user_privilege
    @up = UserPrivilege.where( user_id: params[:user_id], privilege: params[:privilege] ).first
    unless @up
      flash[:error] = "User #{params[:user_id]} doesn't have the #{params[:privilege]} privilege"
      return redirect_to user_detail_admin_path( id: params[:user_id] )
    end
    unless @up.restore!
      flash[:error] = "Failed to restore privilege: #{@up.errors.full_messages.to_sentence}"
    end
    redirect_to user_detail_admin_path( id: params[:user_id] )
  end

  def reset_user_privilege
    @up = UserPrivilege.where( user_id: params[:user_id], privilege: params[:privilege] ).first
    unless @up
      flash[:error] = "User #{params[:user_id]} doesn't have the #{params[:privilege]} privilege"
      return redirect_to user_detail_admin_path( id: params[:user_id] )
    end
    @up&.destroy
    UserPrivilege.check( params[:user_id], params[:privilege] )
    redirect_to user_detail_admin_path( id: params[:user_id] )
  end

  def destroy_user_content
    return unless load_user_content_info

    @records = @display_user.send( @reflection_name ).
      where( "#{@reflection.table_name}.id IN (?)", params[:ids] || [] )
    @records.each( &:destroy )
    flash[:notice] = "Deleted #{@records.size} #{@type.humanize.downcase}"
    redirect_back_or_default( admin_user_content_path( @display_user.id, @type ) )
  end

  def login_as
    unless ( user = User.find_by_id( params[:id] || [params[:user_id]] ) )
      flash[:error] = "That user doesn't exist"
      redirect_back_or_default( :index )
    end
    sign_out :user
    sign_in user

    flash[:notice] = "Logged in as #{user.login}. Be careful, and remember to log out when you're done."
    redirect_to root_path
  end

  private

  def build_test_user_enabled?
    BuildTestUser.enabled?
  end

  def load_user_content_info
    user_id = params[:id] || params[:user_id]
    @display_user = User.find_by_id( user_id )
    @display_user ||= User.find_by_login( user_id )
    @display_user ||= User.find_by_email( user_id.downcase ) unless user_id.blank?
    unless @display_user
      flash[:error] = "User #{user_id} doesn't exist"
      redirect_back_or_default( action: "index" )
      return false
    end

    @type = params[:type] || "observations"
    @reflection_name, @reflection = User.reflections.detect {| k, _r | k.to_s == @type }
    @klass = begin
      Object.const_get( @reflection.class_name )
    rescue StandardError
      nil
    end
    @klass = nil unless @klass < ActiveRecord::Base
    unless @klass
      flash[:error] = "#{params[:type]} doesn't exist"
      redirect_back_or_default( action: "index" )
      return false
    end

    @user_facing_reflections = [
      "annotations",
      "atlases",
      "comments",
      "created_guide_sections",
      "flags_as_flagger",
      "guides",
      "identifications",
      "identifications_for_others",
      "journal_posts",
      "listed_taxa",
      "lists",
      "obsevation_field_values",
      "obsevation_fields",
      "observations",
      "photos",
      "places",
      "posts",
      "projects",
      "quality_metrics",
      "taxa",
      "taxon_names",
      "trips",
      "votes"
    ]

    @all_reflections = {}
    has_many_reflections = User.reflections.select {| _k, v | v.macro == :has_many }
    has_many_reflections.each do | k, reflection |
      # Avoid those pesky :through relats
      next unless reflection.klass.column_names.include?( reflection.foreign_key )

      @all_reflections[k.to_s] = @display_user.send( k ).any?
    end
    true
  end
end
