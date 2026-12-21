# frozen_string_literal: true

module Admin
  # Every flag as the current admin sees it, and who each client flag and experiment is assigned by.
  # Gates are edited in Flipper::UI.
  class FeatureFlagsController < ApplicationController
    before_action :authenticate_user!
    before_action :admin_required

    layout "admin"

    def index
      @feature_keys = FeatureFlagging.feature_keys
      @bucket_settings = FeatureFlagging.bucket_settings
      # Previews what a logged-out app with this X-Installation-ID would get.
      @installation_id = params[:installation_id].to_s.strip.presence
      @installation_id_valid = FeatureFlagging.valid_installation_id?( @installation_id )
      @preview_locale = params[:preview_locale].to_s.strip.presence || I18n.locale.to_s
    end

    # Sets whether a client flag or experiment buckets by account or by app installation.
    def targeting
      key = params[:key].to_s
      if !targetable?( key ) || FeatureFlagSetting::BUCKET_BY.exclude?( params[:bucket_by] )
        flash[:error] = t( :feature_flags_targeting_invalid )
      elsif FeatureFlagging.bucket_by_locked?( key )
        flash[:error] = t( :feature_flags_targeting_locked )
      else
        FeatureFlagSetting.find_or_initialize_by( feature_key: key ).
          update!( bucket_by: params[:bucket_by], user: current_user )
        flash[:notice] = t( :feature_flags_targeting_saved )
      end
      redirect_to admin_feature_flags_path( anchor: key.presence )
    rescue ActiveRecord::ActiveRecordError
      # The flag was deleted, or another admin saved the same setting, between the checks and the write.
      flash[:error] = t( :feature_flags_targeting_invalid )
      redirect_to admin_feature_flags_path
    end

    private

    def targetable?( key )
      FeatureFlagging.kind_of( key ) != :server && FeatureFlagging.feature_keys.include?( key )
    end
  end
end
