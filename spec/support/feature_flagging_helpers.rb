# frozen_string_literal: true

require "flipper/adapters/operation_logger"

# Test doubles for the storage stack, shared by feature_flagging_*_spec files.
module FeatureFlaggingHelpers
  class RaisingAdapter
    include Flipper::Adapter

    Flipper::Adapters::Wrapper::METHODS.each do | method |
      define_method( method ) do | *_args, **_kwargs |
        raise ActiveRecord::StatementInvalid,
          "PG::UndefinedTable: ERROR:  relation \"flipper_features\" does not exist"
      end
    end
  end

  class ExplodingCacheStore < ActiveSupport::Cache::MemoryStore
    def fetch( *_args, **_kwargs )
      raise IOError, "cache exploded"
    end

    def read_multi( *_args, **_kwargs )
      raise IOError, "cache exploded"
    end
  end

  def raising_adapter
    RaisingAdapter.new
  end

  def counting_adapter
    Flipper::Adapters::OperationLogger.new( Flipper::Adapters::Memory.new )
  end

  # One flag of each kind.
  def add_test_flags( flipper = Flipper )
    %i[client_smoke_test server_smoke_test exp_hello_world].each {| key | flipper.add( key ) }
  end

  # One client flag and one experiment set to bucket by installation. The setting references a
  # flipper_features row, which the suite's in-memory Flipper never writes.
  def add_install_test_flags( flipper = Flipper )
    %w(client_smoke_test_by_install exp_hello_world_by_install).each do | key |
      flipper.add( key )
      Flipper::Adapters::ActiveRecord::Feature.find_or_create_by!( key: key )
      FeatureFlagSetting.create!( feature_key: key, bucket_by: "installation" )
    end
  end
end

RSpec.configure do | config |
  config.include FeatureFlaggingHelpers
end
