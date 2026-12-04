# frozen_string_literal: true

class CreateFeatureFlagSettings < ActiveRecord::Migration[6.1]
  def change
    create_table :feature_flag_settings do | t |
      t.string :feature_key, null: false
      t.string :bucket_by, null: false, default: "user"
      # Who last changed the setting.
      t.integer :user_id
      t.timestamps
    end

    add_index :feature_flag_settings, :feature_key, unique: true
    add_check_constraint :feature_flag_settings, "bucket_by IN ('user', 'installation')",
      name: "feature_flag_settings_bucket_by_check"
    # Deleting a flag in Flipper UI deletes its setting; Disable only clears flipper_gates.
    add_foreign_key :feature_flag_settings, :flipper_features,
      column: :feature_key, primary_key: :key, on_delete: :cascade
    add_foreign_key :feature_flag_settings, :users, on_delete: :nullify
  end
end
