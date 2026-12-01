require 'rails_helper'
require Rails.root.join('db/migrate/20261126130000_require_order_for_voucher_redemptions')

RSpec.describe RequireOrderForVoucherRedemptions, use_transactional_fixtures: false do
  before do
    @original_db_config = ActiveRecord::Base.connection_db_config.configuration_hash.deep_dup
    ActiveRecord::Base.connection_pool.disconnect!
    ActiveRecord::Base.establish_connection(adapter: 'sqlite3', database: ':memory:', pool: 1, timeout: 5_000)
    create_legacy_schema(order_foreign_key: !RSpec.current_example.metadata[:without_order_foreign_key])
    insert_parent_records
  end

  after do
    ActiveRecord::Base.connection_pool.disconnect!
    ActiveRecord::Base.establish_connection(@original_db_config)
  end

  it 'rejects NULL order references without changing legacy data or schema' do
    connection.execute("INSERT INTO voucher_redemptions (id, voucher_id, user_id, order_id, status) VALUES (1, 1, 1, NULL, 'reserved')")
    before_rows = redemption_rows

    expect { described_class.new.up }.to raise_error(ActiveRecord::MigrationError, /1 redemption\(s\) have no order/)

    expect(redemption_rows).to eq(before_rows)
    expect(order_id_column.null).to be(true)
  end

  it 'rejects missing order references without changing legacy data or schema', :without_order_foreign_key do
    # This corruption cannot be inserted into the FK-enforced legacy schema; omit only this FK in the isolated fixture.
    connection.execute("INSERT INTO voucher_redemptions (id, voucher_id, user_id, order_id, status) VALUES (1, 1, 1, 999, 'reserved')")
    before_rows = redemption_rows

    expect { described_class.new.up }.to raise_error(ActiveRecord::MigrationError, /missing_order=1, owner_mismatch=0/)

    expect(redemption_rows).to eq(before_rows)
    expect(order_id_column.null).to be(true)
  end

  it 'rejects redemption ownership mismatches without changing legacy data or schema' do
    connection.execute("INSERT INTO voucher_redemptions (id, voucher_id, user_id, order_id, status) VALUES (1, 1, 2, 100, 'reserved')")
    before_rows = redemption_rows

    expect { described_class.new.up }.to raise_error(ActiveRecord::MigrationError, /missing_order=0, owner_mismatch=1/)

    expect(redemption_rows).to eq(before_rows)
    expect(order_id_column.null).to be(true)
  end

  it 'requires order_id and preserves data, uniqueness, and foreign keys for valid rows' do
    connection.execute("INSERT INTO voucher_redemptions (id, voucher_id, user_id, order_id, status) VALUES (1, 1, 1, 100, 'reserved')")
    before_rows = redemption_rows

    described_class.new.up

    expect(redemption_rows).to eq(before_rows)
    expect(order_id_column.null).to be(false)
    order_index = connection.indexes(:voucher_redemptions).find { |index| index.columns == [ 'order_id' ] }
    expect(order_index).to be_present
    expect(order_index.unique).to be(true)
    referenced_tables = connection.select_all("PRAGMA foreign_key_list('voucher_redemptions')").map { |row| row['table'] }
    expect(referenced_tables).to contain_exactly('orders', 'users', 'vouchers')
  end

  private

  def connection
    ActiveRecord::Base.connection
  end

  def create_legacy_schema(order_foreign_key: true)
    connection.execute('CREATE TABLE users (id INTEGER PRIMARY KEY)')
    connection.execute('CREATE TABLE vouchers (id INTEGER PRIMARY KEY)')
    connection.execute('CREATE TABLE orders (id INTEGER PRIMARY KEY, user_id INTEGER NOT NULL REFERENCES users(id))')
    order_reference = order_foreign_key ? ' REFERENCES orders(id)' : ''
    connection.execute(<<~SQL)
      CREATE TABLE voucher_redemptions (
        id INTEGER PRIMARY KEY,
        voucher_id INTEGER NOT NULL REFERENCES vouchers(id),
        user_id INTEGER NOT NULL REFERENCES users(id),
        order_id INTEGER#{order_reference},
        status VARCHAR NOT NULL
      )
    SQL
    connection.add_index(:voucher_redemptions, :order_id, unique: true, name: 'index_voucher_redemptions_on_order_id')
  end

  def insert_parent_records
    connection.execute('INSERT INTO users (id) VALUES (1), (2)')
    connection.execute('INSERT INTO vouchers (id) VALUES (1)')
    connection.execute('INSERT INTO orders (id, user_id) VALUES (100, 1)')
  end

  def redemption_rows
    connection.select_all('SELECT id, voucher_id, user_id, order_id, status FROM voucher_redemptions ORDER BY id').to_a
  end

  def order_id_column
    connection.columns(:voucher_redemptions).find { |column| column.name == 'order_id' }
  end
end
