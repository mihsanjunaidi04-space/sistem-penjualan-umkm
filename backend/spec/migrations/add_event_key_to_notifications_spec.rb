require "rails_helper"
require "tempfile"
require Rails.root.join("db/migrate/20261128090000_add_event_key_to_notifications")

class NotificationMigrationSpecRecord < ActiveRecord::Base
  self.abstract_class = true
end

RSpec.describe AddEventKeyToNotifications do
  let(:database_file) { Tempfile.new([ "notifications-migration", ".sqlite3" ]) }

  before do
    database_file.close
    NotificationMigrationSpecRecord.establish_connection(adapter: "sqlite3", database: database_file.path, timeout: 5_000)
    connection.create_table(:notifications) do |table|
      table.bigint :user_id, null: false
      table.string :type, null: false, limit: 50
      table.string :title, null: false, limit: 180
      table.text :message, null: false
      table.text :data
      table.datetime :read_at
      table.timestamps null: false
    end
  end

  after do
    NotificationMigrationSpecRecord.connection_pool.disconnect!
    database_file.unlink
  end

  def connection
    NotificationMigrationSpecRecord.connection
  end

  def run_migration
    described_class.new.send(:exec_migration, connection, :up)
  end

  def create_legacy_notification(type:, title: "Legacy", message: "Old message", data: nil)
    connection.execute(<<~SQL)
      INSERT INTO notifications (user_id, type, title, message, data, created_at, updated_at)
      VALUES (1, #{connection.quote(type)}, #{connection.quote(title)}, #{connection.quote(message)}, #{connection.quote(data)}, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)
    SQL
    connection.select_value("SELECT last_insert_rowid()").to_i
  end

  it "adds the required key and unique index to an empty table" do
    run_migration

    expect(connection.columns(:notifications).find { |column| column.name == "event_key" }.null).to be(false)
    index = connection.indexes(:notifications).find { |candidate| candidate.name == AddEventKeyToNotifications::INDEX_NAME }
    expect(index.unique).to be(true)
    expect(index.columns).to eq([ "user_id", "event_key" ])
  end

  it "backfills legacy keys without changing historical content" do
    id = create_legacy_notification(type: "order_created", title: "Keep title", message: "Keep message", data: '{"old":"payload"}')

    run_migration

    row = connection.select_one("SELECT * FROM notifications WHERE id = #{id}")
    expect(row.values_at("type", "title", "message", "data")).to eq([ "order_created", "Keep title", "Keep message", '{"old":"payload"}' ])
    expect(row["event_key"]).to eq("legacy:#{id}")
  end

  it "stops before schema changes when historical types are unknown" do
    id = create_legacy_notification(type: "legacy_unknown")

    expect { run_migration }.to raise_error(ActiveRecord::MigrationError, /unknown historical notification types/)

    expect(connection.column_exists?(:notifications, :event_key)).to be(false)
    expect(connection.select_value("SELECT COUNT(*) FROM notifications WHERE id = #{id}").to_i).to eq(1)
  end

  it "rejects duplicate scoped event keys at the database layer" do
    run_migration
    connection.execute("INSERT INTO notifications (user_id, type, title, message, event_key, created_at, updated_at) VALUES (1, 'order_created', 'One', 'One', 'v1:key', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)")

    expect do
      connection.execute("INSERT INTO notifications (user_id, type, title, message, event_key, created_at, updated_at) VALUES (1, 'order_created', 'Two', 'Two', 'v1:key', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)")
    end.to raise_error(ActiveRecord::RecordNotUnique)
  end

  it "stops when the column already exists rather than overwriting local schema changes" do
    connection.add_column(:notifications, :event_key, :string)

    expect { run_migration }.to raise_error(ActiveRecord::MigrationError, /already exists/)
    expect(connection.column_exists?(:notifications, :event_key)).to be(true)
  end
end
