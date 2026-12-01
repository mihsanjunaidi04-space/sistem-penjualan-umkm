require 'rails_helper'

RSpec.describe Voucher, type: :model do
  def voucher(attributes = {})
    described_class.new({ code: ' SAVE20 ', discount_type: 'percentage', discount_value: 20 }.merge(attributes))
  end

  def order_for(user)
    suffix = SecureRandom.hex(4)
    shipping_method = ShippingMethod.create!(name: "Voucher Model #{suffix}", estimated_days: 2, cost: 0, is_active: true)
    Order.create!(order_number: "VOUCHER-MODEL-#{suffix}", user:, shipping_method:, payment_deadline_at: 12.hours.from_now)
  end

  it 'normalizes codes before validation and persistence' do
    record = voucher

    expect(record).to be_valid
    expect(record.code).to eq('SAVE20')
  end

  it 'enforces uniqueness after trimming and uppercasing' do
    described_class.create!(code: 'SAVE20', discount_type: 'fixed', discount_value: 1)
    duplicate = voucher(code: ' save20 ')

    expect(duplicate).not_to be_valid
    expect(duplicate.errors[:code]).to be_present
  end

  it 'requires a positive integer discount and caps percentage at 100' do
    expect(voucher(discount_value: 0)).not_to be_valid
    expect(voucher(discount_value: -1)).not_to be_valid
    expect(voucher(discount_value: 101)).not_to be_valid
    expect(voucher(discount_type: 'fixed', discount_value: 101)).to be_valid
  end

  it 'rejects negative purchase thresholds and usage limits' do
    expect(voucher(minimum_purchase: -1)).not_to be_valid
    expect(voucher(maximum_discount: -1)).not_to be_valid
    expect(voucher(usage_limit: -1)).not_to be_valid
    expect(voucher(per_user_limit: -1)).not_to be_valid
  end

  it 'does not physically delete a voucher without redemptions, including with destroy!' do
    record = described_class.create!(code: 'KEEP-ME', discount_type: 'fixed', discount_value: 100)

    expect(record.destroy).to be(false)
    expect(record.errors[:base]).to include('Voucher tidak dapat dihapus secara fisik. Nonaktifkan voucher.')
    expect(described_class.exists?(record.id)).to be(true)

    expect { record.destroy! }.to raise_error(ActiveRecord::RecordNotDestroyed)
    expect(described_class.exists?(record.id)).to be(true)
  end

  it 'preserves dependent redemption restriction when preventing voucher deletion' do
    record = described_class.create!(code: 'HAS-REDEMPTION', discount_type: 'fixed', discount_value: 100)
    user = User.create!(name: 'Voucher Redemption Owner', email: 'voucher-redemption-owner@example.com', password: 'password123', role: 'customer')
    redemption = VoucherRedemption.create!(voucher: record, user: user, order: order_for(user), status: 'reserved')

    expect(record.destroy).to be(false)
    expect(described_class.exists?(record.id)).to be(true)
    expect(VoucherRedemption.exists?(redemption.id)).to be(true)
  end

  it 'requires an order and rejects a redemption owned by a different user' do
    record = described_class.create!(code: 'OWNERSHIP', discount_type: 'fixed', discount_value: 100)
    owner = User.create!(name: 'Voucher Order Owner', email: 'voucher-order-owner@example.com', password: 'password123', role: 'customer')
    other_user = User.create!(name: 'Voucher Other Owner', email: 'voucher-other-owner@example.com', password: 'password123', role: 'customer')
    order = order_for(owner)

    expect(VoucherRedemption.new(voucher: record, user: owner, status: 'reserved')).not_to be_valid
    mismatched = VoucherRedemption.new(voucher: record, user: other_user, order:, status: 'reserved')
    expect(mismatched).not_to be_valid
    expect(mismatched.errors[:user]).to include('harus sama dengan pemilik order')
  end

  it 'allows deactivation instead of deletion' do
    record = described_class.create!(code: 'DEACTIVATE', discount_type: 'fixed', discount_value: 100)

    expect(record.update!(is_active: false)).to be(true)
    expect(record.reload).to have_attributes(is_active: false)
    expect(described_class.exists?(record.id)).to be(true)
  end
end
