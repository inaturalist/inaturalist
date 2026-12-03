# frozen_string_literal: true

require "spec_helper"

describe FeatureFlagSetting do
  include ActiveSupport::Testing::TimeHelpers

  # The suite's Flipper is in-memory; feature_key references a real flipper_features row.
  let( :flipper ) { Flipper.new( Flipper::Adapters::ActiveRecord.new ) }
  let( :key ) { "client_smoke_test" }

  before { flipper.add( key ) }

  it { is_expected.to belong_to( :user ).optional }
  it { is_expected.to validate_presence_of( :feature_key ) }
  it { is_expected.to validate_inclusion_of( :bucket_by ).in_array( FeatureFlagSetting::BUCKET_BY ) }

  it "buckets by user unless told otherwise" do
    expect( FeatureFlagSetting.create!( feature_key: key ).bucket_by ).to eq "user"
  end

  it "allows one setting per flag" do
    FeatureFlagSetting.create!( feature_key: key )
    expect( FeatureFlagSetting.new( feature_key: key ) ).not_to be_valid
  end

  it "keeps its row when the user who changed it is deleted" do
    user = User.make!
    setting = FeatureFlagSetting.create!( feature_key: key, user: user )
    user.delete
    expect( setting.reload.user_id ).to be_nil
  end

  describe "flipper_features foreign key" do
    it "rejects a key with no Flipper feature" do
      expect { FeatureFlagSetting.create!( feature_key: "client_missing" ) }.
        to raise_error( ActiveRecord::InvalidForeignKey )
    end

    it "deletes the setting when the feature is removed" do
      FeatureFlagSetting.create!( feature_key: key, bucket_by: "installation" )
      flipper.remove( key )
      expect( FeatureFlagSetting.where( feature_key: key ) ).not_to exist
    end

    it "keeps the setting when the feature is disabled" do
      FeatureFlagSetting.create!( feature_key: key, bucket_by: "installation" )
      flipper.enable_percentage_of_actors( key, 50 )
      flipper.disable( key )
      expect( FeatureFlagSetting.find_by( feature_key: key ).bucket_by ).to eq "installation"
    end
  end

  describe "bucket_by_map" do
    it "maps each flag with a setting to its bucket_by" do
      flipper.add( "exp_hello_world" )
      FeatureFlagSetting.create!( feature_key: key, bucket_by: "installation" )
      FeatureFlagSetting.create!( feature_key: "exp_hello_world" )
      expect( FeatureFlagSetting.bucket_by_map ).
        to eq( key => "installation", "exp_hello_world" => "user" )
    end

    it "is empty when no flag has a setting" do
      expect( FeatureFlagSetting.bucket_by_map ).to eq( {} )
    end

    it "is cached under an environment-prefixed key" do
      FeatureFlagSetting.bucket_by_map
      expect( Rails.cache.exist?( "test:feature_flag_settings" ) ).to be true
    end

    it "expires with FeatureFlagging::CACHE_TTL" do
      FeatureFlagSetting.bucket_by_map
      travel( ( FeatureFlagging::CACHE_TTL + 1 ).seconds ) do
        expect( Rails.cache.exist?( "test:feature_flag_settings" ) ).to be false
      end
    end

    it "is refreshed when a setting is created, changed or destroyed" do
      expect( FeatureFlagSetting.bucket_by_map ).to eq( {} )
      setting = FeatureFlagSetting.create!( feature_key: key, bucket_by: "installation" )
      expect( FeatureFlagSetting.bucket_by_map ).to eq( key => "installation" )
      setting.update!( bucket_by: "user" )
      expect( FeatureFlagSetting.bucket_by_map ).to eq( key => "user" )
      setting.destroy!
      expect( FeatureFlagSetting.bucket_by_map ).to eq( {} )
    end
  end
end
