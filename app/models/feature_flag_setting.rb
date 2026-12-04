# frozen_string_literal: true

# Options for a client_ or exp_ Flipper flag that Flipper can't store. No row means the defaults.
class FeatureFlagSetting < ApplicationRecord
  # Which identity a flag's percentage and variant are assigned by.
  BUCKET_BY = %w(user installation).freeze
  CACHE_KEY = "#{Rails.env}:feature_flag_settings".freeze

  # Who last changed the setting.
  belongs_to :user, optional: true

  validates :feature_key, presence: true, uniqueness: true
  validates :bucket_by, inclusion: { in: BUCKET_BY }

  # Same delete-on-write rule as Flipper's cache, so a change applies on the next request.
  after_commit { Rails.cache.delete( CACHE_KEY ) }

  # { "client_x" => "installation", … } for every flag with a row.
  def self.bucket_by_map
    Rails.cache.fetch( CACHE_KEY, expires_in: FeatureFlagging::CACHE_TTL ) do
      pluck( :feature_key, :bucket_by ).to_h
    end
  end
end
