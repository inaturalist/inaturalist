# frozen_string_literal: true

class AddContentHiddenToUsers < ActiveRecord::Migration[6.1]
  disable_ddl_transaction!

  def up
    add_column :users, :content_hidden_at, :datetime
    add_column :users, :content_hidden_by_user_id, :integer
    add_index :users, :content_hidden_at,
      where: "content_hidden_at IS NOT NULL",
      algorithm: :concurrently
  end

  def down
    remove_index :users, :content_hidden_at, algorithm: :concurrently
    remove_column :users, :content_hidden_by_user_id
    remove_column :users, :content_hidden_at
  end
end
