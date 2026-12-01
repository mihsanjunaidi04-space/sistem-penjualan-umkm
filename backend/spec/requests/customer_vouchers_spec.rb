require 'rails_helper'

RSpec.describe 'Customer voucher preview API', type: :request do
  def user(role: 'customer')
    suffix = SecureRandom.hex(4)
    User.create!(name: "Voucher Customer #{suffix}", email: "voucher-customer-#{suffix}@example.com", password: 'password123', role: role)
  end

  def headers(record)
    { 'Authorization' => "Bearer #{JwtService.encode({ user_id: record.id, role: record.role })}" }
  end

  def voucher(attributes = {})
    Voucher.create!({ code: "SAVE#{SecureRandom.hex(3)}", discount_type: 'percentage', discount_value: 20, is_active: true }.merge(attributes))
  end

  def redemption_for(voucher_record, owner, status:)
    suffix = SecureRandom.hex(4)
    shipping_method = ShippingMethod.create!(name: "Voucher Preview #{suffix}", estimated_days: 2, cost: 0, is_active: true)
    order = Order.create!(order_number: "VOUCHER-PREVIEW-#{suffix}", user: owner, shipping_method:, payment_deadline_at: 12.hours.from_now)
    VoucherRedemption.create!(voucher: voucher_record, user: owner, order:, status:)
  end

  def add_cart_item(customer, price: 10_000, quantity: 1, cart: nil)
    suffix = SecureRandom.hex(4)
    category = Category.create!(name: "Voucher Cat #{suffix}", slug: "voucher-cat-#{suffix}")
    product = Product.create!(category:, name: "Voucher Product #{suffix}", slug: "voucher-product-#{suffix}", sku: "VP-#{suffix}", price:, stock_on_hand: 5, reserved_stock: 0, is_active: true)
    cart ||= Cart.find_or_create_by!(user: customer)
    item = cart.cart_items.create!(product:, quantity:)
    [ cart, product, item ]
  end

  def add_inventory_reservation(customer:, product:, quantity:)
    suffix = SecureRandom.hex(4)
    shipping_method = ShippingMethod.create!(name: "Voucher Reservation #{suffix}", description: 'Test shipping', estimated_days: 2, cost: 0, is_active: true)
    order = Order.create!(order_number: "VOUCHER-RES-#{suffix}", user: customer, shipping_method:, status: 'awaiting_payment', subtotal: 0, discount_amount: 0, shipping_cost: 0, total_amount: 0, payment_deadline_at: 12.hours.from_now)
    reservation = InventoryReservation.create!(order:, product:, quantity:, status: 'reserved', expires_at: order.payment_deadline_at)
    product.update!(reserved_stock: product.reserved_stock + quantity)
    reservation
  end

  def inventory_reservation_snapshot
    InventoryReservation.order(:id).map(&:attributes)
  end

  def preview(customer, code, request_headers: headers(customer))
    post '/customer/vouchers/validate', params: { code: }, headers: request_headers, as: :json
  end

  it 'previews a normalized voucher against the current user cart without reserving or mutating resources' do
    customer = user
    other = user
    cart, product, item = add_cart_item(customer, price: 12_503, quantity: 2)
    other_cart, = add_cart_item(other, price: 900_000)
    reservation = add_inventory_reservation(customer:, product:, quantity: 1)
    voucher(code: 'HEMAT20', discount_value: 20)
    reservations_before = inventory_reservation_snapshot
    movement_count = InventoryMovement.count
    idempotency_count = IdempotencyKey.count

    expect do
      preview(customer, '  hemat20  ')
    end.not_to change(VoucherRedemption, :count)

    expect(response).to have_http_status(:ok)
    json = JSON.parse(response.body)
    expect(json.dig('data', 'valid')).to be(true)
    expect(json.dig('data', 'voucher')).to eq({ 'code' => 'HEMAT20', 'discount_type' => 'percentage', 'discount_value' => 20 })
    expect(json.dig('data', 'discount_amount')).to eq(5_001)
    expect(json['message']).to eq('Voucher dapat digunakan.')
    expect(json.dig('data', 'voucher').keys).to match_array(%w[code discount_type discount_value])
    expect(response.body).not_to include(customer.email, other.email, other_cart.id.to_s)
    expect(item.reload.quantity).to eq(2)
    expect(product.reload).to have_attributes(stock_on_hand: 5, reserved_stock: 1)
    expect(inventory_reservation_snapshot).to eq(reservations_before)
    expect(InventoryReservation.find(reservation.id).attributes).to eq(reservations_before.find { |attributes| attributes['id'] == reservation.id })
    expect(cart.reload.cart_items.count).to eq(1)
    expect(Order.where(user: customer).pluck(:id)).to eq([ reservation.order_id ])
    expect(Payment.joins(:order).where(orders: { user_id: customer.id })).to be_empty
    expect(InventoryMovement.count).to eq(movement_count)
    expect(IdempotencyKey.count).to eq(idempotency_count)
  end

  it 'returns a capped fixed preview without including shipping' do
    customer = user
    add_cart_item(customer, price: 4_000, quantity: 2)
    voucher(code: 'FIXED', discount_type: 'fixed', discount_value: 12_000, minimum_purchase: 8_000)

    preview(customer, 'FIXED')

    expect(response).to have_http_status(:ok)
    expect(JSON.parse(response.body).dig('data', 'discount_amount')).to eq(8_000)
  end

  it 'rejects the entire preview when a cart product is inactive' do
    customer = user
    _cart, product, = add_cart_item(customer)
    reservation = add_inventory_reservation(customer:, product:, quantity: 1)
    product.update!(is_active: false)
    voucher(code: 'INACTIVE-PRODUCT')
    reservations_before = inventory_reservation_snapshot

    preview(customer, 'INACTIVE-PRODUCT')

    expect(response).to have_http_status(:unprocessable_content)
    json = JSON.parse(response.body)
    expect(json).to include('success' => false, 'valid' => false)
    expect(json.dig('error', 'code')).to eq('PRODUCT_UNAVAILABLE')
    expect(json.keys).not_to include('data')
    expect(inventory_reservation_snapshot).to eq(reservations_before)
    expect(InventoryReservation.find(reservation.id).attributes).to eq(reservations_before.find { |attributes| attributes['id'] == reservation.id })
  end

  it 'rejects the entire preview when a cart product category is inactive' do
    customer = user
    _cart, product, = add_cart_item(customer)
    product.category.update!(is_active: false)
    voucher(code: 'INACTIVE-CATEGORY')

    preview(customer, 'INACTIVE-CATEGORY')

    expect(response).to have_http_status(:unprocessable_content)
    expect(JSON.parse(response.body)).to include('success' => false, 'valid' => false)
    expect(JSON.parse(response.body).dig('error', 'code')).to eq('PRODUCT_UNAVAILABLE')
  end

  it 'rejects the entire preview when an item quantity exceeds available stock' do
    customer = user
    cart, product, = add_cart_item(customer, quantity: 2)
    reservation = add_inventory_reservation(customer:, product:, quantity: 4)
    voucher(code: 'LOW-STOCK')
    reservations_before = inventory_reservation_snapshot

    preview(customer, 'LOW-STOCK')

    expect(response).to have_http_status(:unprocessable_content)
    expect(JSON.parse(response.body)).to include('success' => false, 'valid' => false)
    expect(JSON.parse(response.body).dig('error', 'code')).to eq('STOCK_UNAVAILABLE')
    expect(inventory_reservation_snapshot).to eq(reservations_before)
    expect(InventoryReservation.find(reservation.id).attributes).to eq(reservations_before.find { |attributes| attributes['id'] == reservation.id })
    expect(cart.reload.cart_items.first.quantity).to eq(2)
  end

  it 'counts existing reservations and never grants a partial discount for a mixed cart' do
    customer = user
    cart, available_product, = add_cart_item(customer, price: 20_000, quantity: 1)
    _same_cart, reserved_product, _item = add_cart_item(customer, price: 80_000, quantity: 2, cart:)
    reserved_product.update!(reserved_stock: 4)
    voucher(code: 'MIXED-CART', discount_type: 'fixed', discount_value: 50_000)
    before = {
      cart_items: cart.cart_items.order(:id).pluck(:id, :quantity),
      stock: Product.where(id: [ available_product.id, reserved_product.id ]).order(:id).pluck(:id, :stock_on_hand, :reserved_stock),
      orders: Order.count,
      payments: Payment.count,
      redemptions: VoucherRedemption.count,
      reservations: inventory_reservation_snapshot,
      movements: InventoryMovement.count,
      idempotency_keys: IdempotencyKey.count
    }

    preview(customer, 'MIXED-CART')

    expect(response).to have_http_status(:unprocessable_content)
    json = JSON.parse(response.body)
    expect(json).to include('success' => false, 'valid' => false)
    expect(json.dig('error', 'code')).to eq('STOCK_UNAVAILABLE')
    expect(json.keys).not_to include('data')
    expect(cart.cart_items.order(:id).pluck(:id, :quantity)).to eq(before[:cart_items])
    expect(Product.where(id: [ available_product.id, reserved_product.id ]).order(:id).pluck(:id, :stock_on_hand, :reserved_stock)).to eq(before[:stock])
    expect(Order.count).to eq(before[:orders])
    expect(Payment.count).to eq(before[:payments])
    expect(VoucherRedemption.count).to eq(before[:redemptions])
    expect(inventory_reservation_snapshot).to eq(before[:reservations])
    expect(InventoryMovement.count).to eq(before[:movements])
    expect(IdempotencyKey.count).to eq(before[:idempotency_keys])
  end

  it 'returns authentication and authorization failures with valid false' do
    post '/customer/vouchers/validate', params: { code: 'SAVE' }, as: :json
    expect(response).to have_http_status(:unauthorized)
    unauthenticated_json = JSON.parse(response.body)
    expect(unauthenticated_json).to include('success' => false, 'valid' => false)
    expect(unauthenticated_json.dig('error', 'code')).to eq('AUTHENTICATION_REQUIRED')

    post '/customer/vouchers/validate', params: { code: 'SAVE' }, headers: { 'Authorization' => 'Bearer invalid-token' }, as: :json
    expect(response).to have_http_status(:unauthorized)
    invalid_token_json = JSON.parse(response.body)
    expect(invalid_token_json).to include('success' => false, 'valid' => false)
    expect(invalid_token_json.dig('error', 'code')).to eq('INVALID_TOKEN')

    admin = user(role: 'admin')
    preview(admin, 'SAVE')
    expect(response).to have_http_status(:forbidden)
    forbidden_json = JSON.parse(response.body)
    expect(forbidden_json).to include('success' => false, 'valid' => false)
    expect(forbidden_json.dig('error', 'code')).to eq('FORBIDDEN')
    expect(forbidden_json.keys).not_to include('data')
  end

  it 'rejects missing or blank codes with HTTP 400 and valid false' do
    customer = user

    post '/customer/vouchers/validate', params: {}, headers: headers(customer), as: :json
    expect(response).to have_http_status(:bad_request)
    expect(JSON.parse(response.body)).to include('success' => false, 'valid' => false)
    expect(JSON.parse(response.body).dig('error', 'code')).to eq('INVALID_REQUEST')

    preview(customer, '   ')
    expect(response).to have_http_status(:bad_request)
    expect(JSON.parse(response.body)).to include('success' => false, 'valid' => false)

    post '/customer/vouchers/validate', params: { code: [ 'SAVE' ] }, headers: headers(customer), as: :json
    expect(response).to have_http_status(:bad_request)
    expect(JSON.parse(response.body)).to include('success' => false, 'valid' => false)
  end

  it 'rejects an empty cart with CART_EMPTY and does not create a cart' do
    customer = user

    preview(customer, 'SAVE')

    expect(response).to have_http_status(:unprocessable_content)
    expect(JSON.parse(response.body)).to include('success' => false, 'valid' => false)
    expect(JSON.parse(response.body).dig('error', 'code')).to eq('CART_EMPTY')
    expect(Cart.where(user: customer)).to be_empty
  end

  it 'does not read another customer cart when the current customer has no cart' do
    customer = user
    another_customer = user
    add_cart_item(another_customer, price: 1_000_000)
    voucher(code: 'MINIMUM', minimum_purchase: 100_000)

    preview(customer, 'MINIMUM')

    expect(response).to have_http_status(:unprocessable_content)
    expect(JSON.parse(response.body).dig('error', 'code')).to eq('CART_EMPTY')
    expect(response.body).not_to include('VOUCHER_MINIMUM_NOT_MET')
  end

  it 'returns each agreed voucher business error with HTTP 422 and valid false' do
    customer = user
    add_cart_item(customer, price: 10_000)
    inactive = voucher(code: 'INACTIVE', is_active: false)
    future = voucher(code: 'FUTURE', starts_at: 1.day.from_now)
    expired = voucher(code: 'EXPIRED', expires_at: Time.current)
    minimum = voucher(code: 'MINIMUM', minimum_purchase: 20_000)
    global = voucher(code: 'GLOBAL', usage_limit: 1)
    per_user = voucher(code: 'PERUSER', per_user_limit: 1)
    redemption_for(global, user, status: 'used')
    redemption_for(per_user, customer, status: 'reserved')

    cases = {
      'UNKNOWN' => 'VOUCHER_INVALID',
      inactive.code => 'VOUCHER_INACTIVE',
      future.code => 'VOUCHER_NOT_STARTED',
      expired.code => 'VOUCHER_EXPIRED',
      minimum.code => 'VOUCHER_MINIMUM_NOT_MET',
      global.code => 'VOUCHER_USAGE_LIMIT_REACHED',
      per_user.code => 'VOUCHER_USER_LIMIT_REACHED'
    }

    cases.each do |code, expected_code|
      preview(customer, code)
      expect(response).to have_http_status(:unprocessable_content), "expected #{expected_code} for #{code}"
      json = JSON.parse(response.body)
      expect(json).to include('success' => false, 'valid' => false)
      expect(json.dig('error', 'code')).to eq(expected_code)
      expect(json.dig('error', 'message')).to be_present
      expect(json.dig('error', 'details')).to eq({})
      expect(json.keys).not_to include('data')
    end
  end
end
