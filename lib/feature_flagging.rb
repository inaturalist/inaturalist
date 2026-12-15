# frozen_string_literal: true

require "digest"

# Facade over the flipper gem; reads fail closed so pages render during the deploy→migration window.
#   FeatureFlagging.enabled?( :some_flag, current_user )
#   FeatureFlagging.flags_for( current_user )       # => { client_some_flag: false }
#   FeatureFlagging.variant( :some_experiment, current_user )  # => "treatment"
#   FeatureFlagging.flags_for( current_user, installation_id: request.headers["X-Installation-ID"] )
#   FeatureFlagging.enabled?( :some_flag, nil, locale: "fr" )  # locale defaults to I18n.locale
# Flags are created at runtime in Flipper::UI; the key prefix decides exposure (see kind_of).
# A client_ or exp_ flag buckets by account unless its FeatureFlagSetting says app installation
# (see bucket_by), so the key stays the same whichever is chosen.
module FeatureFlagging
  # client_* flags are exposed through GET /feature_flags; other names stay server-side.
  CLIENT_PREFIX = "client_"
  # exp_<name> gates enrollment in experiment <name>.
  EXPERIMENT_PREFIX = "exp_"
  # Apps send a uuid; anything else is ignored rather than becoming an actor.
  INSTALLATION_ID_PATTERN = /\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/
  # Fixed equal split; changing order or length reshuffles every actor.
  VARIANTS = %w(control treatment).freeze
  # The gates a request's other identity may still open; percentage gates are left out on purpose.
  TARGETING_GATES = [Flipper::Gates::Actor.new, Flipper::Gates::Group.new].freeze
  # A request with no id can only be matched by a group (e.g. locale_en), never by an actor or percentage.
  ANONYMOUS_GATES = [Flipper::Gates::Group.new].freeze

  # Matches "en" and "en-*" but not "eng".
  ENGLISH_LOCALE = /\Aen(-|\z)/
  # Flipper groups matching the request locale; plain group gates, so they add to other gates.
  # Add a language here to offer it in Flipper UI.
  LOCALE_GROUPS = {
    locale_en: ->( locale ) { ENGLISH_LOCALE.match?( locale ) },
    locale_not_en: ->( locale ) { !ENGLISH_LOCALE.match?( locale ) }
  }.freeze

  # Cache TTL bounds staleness for raw SQL writes or lagging replica reads.
  CACHE_TTL = 10

  # Where admins set bucket_by; Flipper::UI is mounted below it.
  ADMIN_PATH = "/admin/feature_flags"

  # Per process; an unknown key warns once instead of on every check.
  UNKNOWN_KEY_WARNINGS = Concurrent::Map.new

  class << self
    def build_adapter( base: Flipper::Adapters::ActiveRecord.new, cache: shared_cache, ttl: CACHE_TTL )
      adapter = base
      if cache
        adapter = Flipper::Adapters::ActiveSupportCacheStore.new( adapter, cache, ttl, prefix: "#{Rails.env}:" )
      end
      FeatureFlagging::FailClosedAdapter.new( adapter )
    end

    def shared_cache( store = Rails.cache )
      store if store.is_a?( ActiveSupport::Cache::MemCacheStore )
    end

    # :client, :experiment, or :server; a bare prefix is server-only.
    def kind_of( key )
      key = key.to_s
      if key.start_with?( CLIENT_PREFIX ) && key.length > CLIENT_PREFIX.length
        :client
      elsif key.start_with?( EXPERIMENT_PREFIX ) && key.length > EXPERIMENT_PREFIX.length
        :experiment
      else
        :server
      end
    end

    # The identity a flag's percentages and variants follow: :user, or :installation so that logging
    # in keeps the assignment. nil when the settings can't be read. Server-only flags always follow
    # the user and never read the settings.
    def bucket_by( key, settings = bucket_settings_for( key ) )
      return :user if kind_of( key ) == :server
      return nil if settings.nil?

      ( settings[key.to_s] == "installation" ) ? :installation : :user
    end

    # bucket_by may change only while a flag has no gate: afterwards it would move everyone to a new
    # percentage bucket and variant. Disabling the flag in Flipper::UI clears its gates.
    def bucket_by_locked?( key )
      !Flipper[key].off?
    rescue StandardError
      true
    end

    # { "client_x" => "installation", … } for flags with a FeatureFlagSetting, or nil when it can't be
    # read. Read it once and pass it to flags_for and experiments_for when calling both.
    def bucket_settings
      ::FeatureFlagSetting.bucket_by_map
    rescue StandardError => e
      # Deploy → migrate window: with no table no flag buckets by installation, so nothing is guessed.
      return {} if e.is_a?( ActiveRecord::StatementInvalid ) && e.cause.is_a?( PG::UndefinedTable )

      Rails.logger.error "[FeatureFlagging] reading feature flag settings failed, " \
        "treating client flags and experiments as off: #{e.message}"
      nil
    end

    def valid_installation_id?( installation_id )
      installation_id.is_a?( String ) && INSTALLATION_ID_PATTERN.match?( installation_id )
    end

    def locale_in_group?( group, locale )
      matcher = LOCALE_GROUPS[group.to_sym]
      locale = locale.to_s
      return false if matcher.nil? || locale.blank?

      matcher.call( locale )
    end

    # Every Flipper group; called after boot from config/initializers/flipper.rb. Blocks receive a
    # RequestActor and are duck-typed so User isn't loaded at boot.
    def register_groups
      register_group( :admins ) {| actor | actor.respond_to?( :is_admin? ) && actor.is_admin? }
      LOCALE_GROUPS.each_key do | group |
        register_group( group ) {| actor | actor.respond_to?( :locale ) && locale_in_group?( group, actor.locale ) }
      end
    end

    def experiment_name( key )
      key.to_s.delete_prefix( EXPERIMENT_PREFIX ).to_sym
    end

    def experiment_flag( experiment )
      :"#{EXPERIMENT_PREFIX}#{experiment}"
    end

    # Every stored flag key, sorted so payloads are byte-stable.
    def feature_keys
      Flipper.features.map( &:key ).sort
    rescue StandardError => e
      Rails.logger.error "[FeatureFlagging] listing features failed, treating as none: #{e.message}"
      []
    end

    # Shown in Flipper::UI so admins can see what a prefix does and who the flag is assigned by.
    def description_for( key, settings = bucket_settings_for( key ) )
      kind = kind_of( key )
      description = case kind
      when :client
        "Client-visible flag: sent to web and apps as flags.#{key}"
      when :experiment
        name = experiment_name( key )
        "Experiment: enrolls actors into #{name} (#{VARIANTS.join( '/' )}); reported as experiments.#{name}"
      else
        "Server-only flag: read by Rails code only"
      end
      return description if kind == :server

      bucket = { installation: "app installation, logged out or in", user: "account" }[bucket_by( key, settings )]
      return description unless bucket

      # Flipper::UI drops the link in its list and keeps it on the flag's own page.
      link = %(<a href="#{ADMIN_PATH}##{ERB::Util.url_encode( key.to_s )}">Feature flags page</a>)
      "#{description}; buckets by #{bucket} (set on the #{link})"
    end

    # actor: a User, nil, or anything else responding to #flipper_id
    # installation_id: the app's X-Installation-ID; flags that bucket by installation use it
    # locale: matched by the locale_ groups; the app's language on GET /feature_flags
    def enabled?( key, actor = nil, installation_id: nil, locale: I18n.locale )
      key = key.to_sym
      unless exists?( key )
        warn_unknown( key )
        return false
      end

      evaluate( key, resolve_request( actor, installation_id, locale ), bucket_settings_for( key ) )
    end

    # Client flag map for GET /feature_flags.
    def flags_for( actor = nil, installation_id: nil, locale: I18n.locale, settings: bucket_settings )
      request = resolve_request( actor, installation_id, locale )
      preload_exposed_flags
      client_keys.to_h {| key | [key.to_sym, evaluate( key.to_sym, request, settings )] }
    end

    # MD5 bucketing ensures independent experiment assignments; CRC32 linearity fails.
    def variant( experiment, actor = nil, installation_id: nil, locale: I18n.locale )
      experiment = experiment.to_sym
      flag = experiment_flag( experiment )
      unless exists?( flag )
        warn_unknown( flag )
        return nil
      end

      variant_for( experiment, resolve_request( actor, installation_id, locale ), bucket_settings )
    end

    # Variant map keyed by experiment name for GET /feature_flags.
    def experiments_for( actor = nil, installation_id: nil, locale: I18n.locale, settings: bucket_settings )
      request = resolve_request( actor, installation_id, locale )
      preload_exposed_flags
      experiment_keys.to_h do | key |
        name = experiment_name( key )
        [name, variant_for( name, request, settings )]
      end
    end

    def reset_unknown_key_warnings
      UNKNOWN_KEY_WARNINGS.clear
    end

    private

    def register_group( name, & )
      Flipper.register( name, & ) unless Flipper.group_exists?( name )
    end

    # One batched gate read for both maps instead of one per flag; the second call finds them memoized.
    # Only while the request Memoizer is on: otherwise nothing keeps the batch. Global preload stays
    # off so pages that read no flag do no Flipper work.
    def preload_exposed_flags
      return unless Flipper.memoizing?

      Flipper.preload( feature_keys.reject {| key | kind_of( key ) == :server } )
    end

    def client_keys
      feature_keys.select {| key | kind_of( key ) == :client }
    end

    def experiment_keys
      feature_keys.select {| key | kind_of( key ) == :experiment }
    end

    def variant_for( experiment, request, settings )
      flag = experiment_flag( experiment )
      actor = actor_for_key( flag, request, settings )
      return nil if actor.nil?
      return nil unless evaluate( flag, request, settings )

      VARIANTS[bucket( "#{experiment}:#{actor.flipper_id}" ) % VARIANTS.size]
    end

    # MD5 bucket stable across releases for analysis.
    def bucket( key )
      Digest::MD5.hexdigest( key )[0, 8].to_i( 16 )
    end

    def exists?( key )
      Flipper.exist?( key )
    rescue StandardError => e
      Rails.logger.error "[FeatureFlagging] #{key} existence check failed, treating as off: #{e.message}"
      false
    end

    def warn_unknown( key )
      return unless UNKNOWN_KEY_WARNINGS.put_if_absent( key.to_sym, true ).nil?

      Rails.logger.warn "[FeatureFlagging] unknown feature flag #{key}, treating as off; " \
        "create it at #{ADMIN_PATH}/flipper"
    end

    # Off when the settings couldn't be read: assuming :user would move every flag that buckets by
    # installation to user buckets until the read works again.
    def evaluate( key, request, settings )
      return false if bucket_by( key, settings ).nil?

      actor = actor_for_key( key, request, settings )
      return true if actor ? Flipper.enabled?( key, actor ) : Flipper.enabled?( key )

      targeted?( key, request )
    rescue StandardError => e
      Rails.logger.error "[FeatureFlagging] #{key} evaluation failed, treating as off: #{e.message}"
      false
    end

    # Flipper saw only the bucketing id. An actor or group gate may still name the request's other
    # identity, so run just those two over both; passing both to Flipper would re-roll percentages at login.
    # With no identity, only groups run, over the id-less request, so locale_ groups reach logged-out visitors.
    def targeted?( key, request )
      identities = request.identities
      gates = TARGETING_GATES
      if identities.empty?
        identities = [request]
        gates = ANONYMOUS_GATES
      end

      context = Flipper::FeatureCheckContext.new(
        feature_name: key,
        values: Flipper[key].gate_values,
        actors: identities.map {| identity | Flipper::Types::Actor.wrap( identity ) }
      )
      gates.any? {| gate | gate.open?( context ) }
    end

    def resolve_request( actor, installation_id, locale )
      installation_id = nil unless valid_installation_id?( installation_id )
      FeatureFlagging::RequestActor.new( resolve_actor( actor ), installation_id, locale: locale )
    end

    # Server-only flags can't bucket by installation, so they skip the read and its failure mode.
    def bucket_settings_for( key )
      ( kind_of( key ) == :server ) ? {} : bucket_settings
    end

    def actor_for_key( key, request, settings )
      request.bucketed_by( bucket_by( key, settings ) )
    end

    # Logged-out mobile shares User(id: -1); guard prevents percentage gates misfire.
    def resolve_actor( actor )
      return nil if actor.blank?
      return nil if actor.respond_to?( :anonymous? ) && actor.anonymous?
      return actor if actor.respond_to?( :flipper_id )

      raise ArgumentError, "feature flag actor must respond to #flipper_id, got #{actor.class}"
    end
  end
end
