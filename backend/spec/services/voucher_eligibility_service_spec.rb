require 'rails_helper'

RSpec.describe VoucherEligibilityService do
  def user
    suffix = SecureRandom.hex(4)
    User.create!(name: "Voucher Service #{suffix}", email: "voucher-service-#{suffix}@example.com", password: 'password123', role: 'customer')
  end

  def voucher(attributes = {})
    Voucher.create!({ code: "SAVE#{SecureRandom.hex(3)}", discount_type: 'percentage', discount_value: 20, is_active: true }.merge(attributes))
  end

  def redemption_for(voucher, user, status:)
    suffix = SecureRandom.hex(4)
    shipping_method = ShippingMethod.create!(name: "Voucher Eligibility #{suffix}", estimated_days: 2, cost: 0, is_active: true)
    order = Order.create!(order_number: "VOUCHER-ELIGIBILITY-#{suffix}", user:, shipping_method:, payment_deadline_at: 12.hours.from_now)
    VoucherRedemption.create!(voucher:, user:, order:, status:)
  end

  it 'calculates fixed discounts without exceeding product subtotal' do
    result = described_class.call(voucher: voucher(discount_type: 'fixed', discount_value: 20_000), user: user, subtotal: 12_000)

    expect(result).to be_valid
    expect(result.discount_amount).to eq(12_000)
  end

  it 'floors percentage discounts to whole rupiah and applies a positive maximum' do
    capped = described_class.call(voucher: voucher(discount_value: 25, maximum_discount: 1_000), user: user, subtotal: 5_003)
    uncapped = described_class.call(voucher: voucher(discount_value: 25), user: user, subtotal: 5_003)

    expect(capped.discount_amount).to eq(1_000)
    expect(uncapped.discount_amount).to eq(1_250)
  end

  it 'treats zero maximum discount as unlimited and checks minimum before discount' do
    current_user = user
    unlimited = voucher(maximum_discount: 0, minimum_purchase: 5_000)

    expect(described_class.call(voucher: unlimited, user: current_user, subtotal: 5_000).discount_amount).to eq(1_000)
    result = described_class.call(voucher: unlimited, user: current_user, subtotal: 4_999)
    expect(result).not_to be_valid
    expect(result.code).to eq('VOUCHER_MINIMUM_NOT_MET')
  end

  it 'uses inclusive start and exclusive expiry timestamps' do
    current_time = Time.zone.parse('2026-01-10 12:00:00')
    starts_now = voucher(starts_at: current_time, expires_at: current_time + 1.hour)
    expires_now = voucher(starts_at: current_time - 1.hour, expires_at: current_time)

    expect(described_class.call(voucher: starts_now, user: user, subtotal: 10_000, now: current_time)).to be_valid
    expired = described_class.call(voucher: expires_now, user: user, subtotal: 10_000, now: current_time)
    expect(expired.code).to eq('VOUCHER_EXPIRED')
  end

  it 'enforces global and per-user limits using reserved and used but excluding released' do
    current_user = user
    other_user = user
    limited = voucher(usage_limit: 2, per_user_limit: 1)
    redemption_for(limited, current_user, status: 'released')
    redemption_for(limited, current_user, status: 'used')

    user_limited = described_class.call(voucher: limited, user: current_user, subtotal: 10_000)
    expect(user_limited.code).to eq('VOUCHER_USER_LIMIT_REACHED')

    redemption_for(limited, other_user, status: 'reserved')
    global_limited = described_class.call(voucher: limited, user: user, subtotal: 10_000)
    expect(global_limited.code).to eq('VOUCHER_USAGE_LIMIT_REACHED')
  end

  it 'treats zero global and per-user limits as unlimited' do
    current_user = user
    unlimited = voucher(usage_limit: 0, per_user_limit: 0)
    redemption_for(unlimited, current_user, status: 'used')

    result = described_class.call(voucher: unlimited, user: current_user, subtotal: 10_000)
    expect(result).to be_valid
  end

  it 'returns distinct eligibility codes without exposing quota counts' do
    inactive = voucher(is_active: false)
    future = voucher(starts_at: 1.day.from_now)

    expect(described_class.call(voucher: nil, user: user, subtotal: 10_000).code).to eq('VOUCHER_INVALID')
    expect(described_class.call(voucher: inactive, user: user, subtotal: 10_000).code).to eq('VOUCHER_INACTIVE')
    expect(described_class.call(voucher: future, user: user, subtotal: 10_000).code).to eq('VOUCHER_NOT_STARTED')
  end
end
