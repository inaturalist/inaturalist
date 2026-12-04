# frozen_string_literal: true

# Lazy block: the app boots before db:migrate runs and before FeatureFlagging autoloads.
Flipper.configure do | config |
  config.adapter { FeatureFlagging.build_adapter }
end

flipper_config = Rails.application.config.flipper

# One gate read per flag per request instead of one per check.
flipper_config.memoize = true

# No preload: a request that reads no flag does no Flipper work.
flipper_config.preload = false

# App-side checks treat unknown keys as off with a warning; see FeatureFlagging.enabled?.
flipper_config.strict = false

flipper_config.log = false

# Groups live in FeatureFlagging.register_groups; after boot so FeatureFlagging isn't autoloaded mid-initializer.
Rails.application.config.after_initialize { FeatureFlagging.register_groups }

# English literals below: Flipper::UI is an untranslated third-party admin app.
Flipper::UI.configure do | config |
  config.banner_text = "#{Rails.env} — flag changes take effect on the next request. " \
    "Name a flag <code>client_…</code> to send it to web and mobile, <code>exp_…</code> to run a " \
    "control/treatment experiment; any other name is read by server code only. " \
    "Before enabling a <code>client_…</code> or <code>exp_…</code> flag, choose on the " \
    "<a href=\"/admin/feature_flags\">Feature flags page</a> whether it targets accounts or app " \
    "installations: the choice locks once the flag has a gate, and Import does not carry it. " \
    "Groups <code>locale_en</code> / <code>locale_not_en</code> enable a flag for everyone using the site " \
    "or app in English / any other language, logged in or out. Like every gate they add to the others, " \
    "so a percentage does not narrow them."
  config.banner_class = "danger"
  # Literal path: naming FeatureFlagging here would autoload it mid-initializer.
  config.nav_items << { title: "Targeting", href: "/admin/feature_flags" }

  config.descriptions_source = lambda do | keys |
    settings = FeatureFlagging.bucket_settings
    keys.index_with {| key | FeatureFlagging.description_for( key, settings ) }
  end
  config.show_feature_description_in_list = true

  config.confirm_fully_enable = true
  config.feature_removal_enabled = true

  # Disabled to avoid external script (CSP concern) and cloud advertisement.
  config.version_check_enabled = false
  config.cloud_recommendation = false
end
