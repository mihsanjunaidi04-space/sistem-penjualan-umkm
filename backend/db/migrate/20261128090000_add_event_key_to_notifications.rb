class AddEventKeyToNotifications < ActiveRecord::Migration[8.1]
  ALLOWED_TYPES = %w[
    order_created
    payment_approved
    payment_rejected
    payment_expired
    order_cancelled
    order_shipped
    order_completed
  ].freeze

  INDEX_NAME = "index_notifications_on_user_id_and_event_key"

  def up
    raise ActiveRecord::MigrationError, "notifications.event_key already exists; inspect the existing schema before migrating" if column_exists?(:notifications, :event_key)

    unknown_types = select_values(<<~SQL)
      SELECT DISTINCT type
      FROM notifications
      WHERE type IS NULL OR type NOT IN (#{ALLOWED_TYPES.map { |type| quote(type) }.join(", ")})
      ORDER BY type
    SQL
    if unknown_types.any?
      raise ActiveRecord::MigrationError, "Cannot add notification event keys; unknown historical notification types: #{unknown_types.map(&:inspect).join(', ')}"
    end

    add_column :notifications, :event_key, :string, limit: 180
    execute "UPDATE notifications SET event_key = 'legacy:' || id WHERE event_key IS NULL"

    null_keys = select_value("SELECT COUNT(*) FROM notifications WHERE event_key IS NULL").to_i
    raise ActiveRecord::MigrationError, "Cannot add notification event keys; #{null_keys} historical rows remain without an event key" unless null_keys.zero?

    change_column_null :notifications, :event_key, false
    add_index :notifications, [ :user_id, :event_key ], unique: true, name: INDEX_NAME
  end

  def down
    remove_index :notifications, name: INDEX_NAME
    remove_column :notifications, :event_key
  end
end
