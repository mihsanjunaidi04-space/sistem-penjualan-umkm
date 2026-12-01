require 'rails_helper'

RSpec.describe 'M8 order, cancellation, and shipping API', type: :request do
  def user(role: 'customer', suffix: SecureRandom.hex(4))
    User.create!(name: "M8 User #{suffix}", email: "m8-#{suffix}@example.com", password: 'password123', role: role)
  end

  def headers(record)
    { 'Authorization' => "Bearer #{JwtService.encode({ user_id: record.id, role: record.role })}" }
  end

  def order_for(customer, payment_status: 'pending')
    category = Category.create!(name: "M8 Cat #{SecureRandom.hex(3)}", slug: "m8-cat-#{SecureRandom.hex(3)}")
    product = Product.create!(category: category, name: 'M8 product', slug: "m8-product-#{SecureRandom.hex(3)}", sku: "M8-#{SecureRandom.hex(3)}", price: 50_000, stock_on_hand: 3, reserved_stock: 1, is_active: true)
    method = ShippingMethod.create!(name: "M8 ship #{SecureRandom.hex(3)}", estimated_days: 2, cost: 0, is_active: true)
    order = Order.create!(order_number: "M8-#{SecureRandom.hex(5)}", user: customer, shipping_method: method, status: payment_status == 'paid' ? 'processing' : 'awaiting_payment', subtotal: 50_000, shipping_cost: 0, total_amount: 50_000, recipient_name_snapshot: 'Penerima M8', recipient_phone_snapshot: '0800000000', shipping_address_snapshot: 'Alamat M8', payment_deadline_at: 12.hours.from_now)
    OrderItem.create!(order: order, product: product, product_name_snapshot: product.name, sku_snapshot: product.sku, unit_price: 50_000, quantity: 1, subtotal: 50_000)
    InventoryReservation.create!(order: order, product: product, quantity: 1, status: payment_status == 'paid' ? 'converted' : 'reserved', expires_at: order.payment_deadline_at, converted_at: payment_status == 'paid' ? Time.current : nil)
    payment = Payment.create!(order: order, payment_method: 'manual_transfer', amount: 50_000, status: payment_status)
    [ order, product, payment ]
  end

  it 'keeps customer ownership and returns shipment/cancellation data' do
    owner = user
    other = user
    order, = order_for(owner)
    get "/customer/orders/#{order.id}", headers: headers(other)
    expect(response).to have_http_status(:not_found)
    get "/customer/orders/#{order.id}", headers: headers(owner)
    expect(response).to have_http_status(:ok)
    expect(JSON.parse(response.body).dig('data', 'order', 'shipment')).to be_nil
    expect(JSON.parse(response.body).dig('data', 'order')).to include('discount_amount' => 0, 'voucher_code' => nil)
    expect(JSON.parse(response.body).dig('data', 'order', 'cancellation_requests')).to eq([])
    get '/customer/orders', headers: headers(owner)
    expect(response).to have_http_status(:ok)
    expect(JSON.parse(response.body).dig('data', 'orders', 0)).to include('discount_amount' => 0, 'voucher_code' => nil)
  end

  it 'submits cancellation, blocks payment approval, and releases reservation atomically when approved' do
    customer = user
    admin = user(role: 'admin')
    order, product, payment = order_for(customer)
    proof = PaymentProof.create!(payment: payment, storage_key: 'test-proof', original_filename: 'proof.png', mime_type: 'image/png', file_size: 10, uploaded_at: Time.current, status: 'submitted')
    payment.update!(status: 'waiting_verification')
    post "/customer/orders/#{order.id}/cancellation-requests", params: { reason: 'Salah alamat' }, headers: headers(customer), as: :json
    expect(response).to have_http_status(:created)
    cancellation_id = JSON.parse(response.body).dig('data', 'cancellation_request', 'id')
    post "/admin/payments/#{payment.id}/approve", headers: headers(admin)
    expect(response).to have_http_status(:unprocessable_content)
    expect(payment.reload.status).to eq('waiting_verification')
    post "/admin/cancellation-requests/#{cancellation_id}/approve", headers: headers(admin)
    expect(response).to have_http_status(:ok)
    expect(order.reload.status).to eq('cancelled')
    expect(payment.reload.status).to eq('rejected')
    expect(proof.reload.status).to eq('rejected')
    expect(product.reload.reserved_stock).to eq(0)
    expect(order.inventory_reservations.first.reload.status).to eq('released')
    expect(InventoryMovement.where(order: order, movement_type: 'reservation_release').count).to eq(1)
    expect(Notification.where(user: customer, type: 'order_cancelled').count).to eq(1)
    expect(Notification.where(user: customer, type: 'payment_rejected')).to be_empty
  end

  it 'releases reserved voucher use on approved cancellation but retains it when cancellation is rejected' do
    customer = user
    admin = user(role: 'admin')
    order, = order_for(customer)
    voucher = Voucher.create!(code: "CANCEL-#{SecureRandom.hex(3)}", discount_type: 'fixed', discount_value: 1_000)
    order.update!(voucher_code_snapshot: voucher.code, discount_amount: 1_000)
    redemption = VoucherRedemption.create!(voucher:, user: customer, order:, status: 'reserved', reserved_at: Time.current)

    post "/customer/orders/#{order.id}/cancellation-requests", params: { reason: 'Berubah pikiran' }, headers: headers(customer), as: :json
    cancellation_id = JSON.parse(response.body).dig('data', 'cancellation_request', 'id')
    post "/admin/cancellation-requests/#{cancellation_id}/reject", params: { admin_note: 'Tetap diproses.' }, headers: headers(admin), as: :json
    expect(response).to have_http_status(:ok)
    expect(redemption.reload.status).to eq('reserved')

    post "/customer/orders/#{order.id}/cancellation-requests", params: { reason: 'Berubah pikiran lagi' }, headers: headers(customer), as: :json
    cancellation_id = JSON.parse(response.body).dig('data', 'cancellation_request', 'id')
    post "/admin/cancellation-requests/#{cancellation_id}/approve", headers: headers(admin)
    expect(response).to have_http_status(:ok)
    expect(redemption.reload.status).to eq('released')
  end

  it 'allows rejected cancellation to continue payment and prevents duplicate active requests' do
    customer = user
    admin = user(role: 'admin')
    order, = order_for(customer)
    post "/customer/orders/#{order.id}/cancellation-requests", params: { reason: 'Berubah pikiran' }, headers: headers(customer), as: :json
    cancellation_id = JSON.parse(response.body).dig('data', 'cancellation_request', 'id')
    post "/customer/orders/#{order.id}/cancellation-requests", params: { reason: 'Kirim ulang' }, headers: headers(customer), as: :json
    expect(response).to have_http_status(:unprocessable_content)
    post "/admin/cancellation-requests/#{cancellation_id}/reject", params: { admin_note: 'Pesanan tetap diproses sesuai kebijakan.' }, headers: headers(admin), as: :json
    expect(response).to have_http_status(:ok)
    expect(order.reload.status).to eq('awaiting_payment')
  end

  it 'manages one shipment through valid transitions and keeps order shipped after delivery' do
    admin = user(role: 'admin')
    order, = order_for(user, payment_status: 'paid')
    post "/admin/orders/#{order.id}/shipments", headers: headers(admin)
    expect(response).to have_http_status(:created)
    shipment_id = JSON.parse(response.body).dig('data', 'shipment', 'id')
    post "/admin/orders/#{order.id}/shipments", headers: headers(admin)
    expect(response).to have_http_status(:unprocessable_content)
    patch "/admin/shipments/#{shipment_id}/pack", headers: headers(admin)
    expect(response).to have_http_status(:ok)
    patch "/admin/shipments/#{shipment_id}/ship", params: { tracking_number: '' }, headers: headers(admin), as: :json
    expect(response).to have_http_status(:unprocessable_content)
    patch "/admin/shipments/#{shipment_id}/ship", params: { tracking_number: 'RESI-M8-001' }, headers: headers(admin), as: :json
    expect(response).to have_http_status(:ok)
    patch "/admin/shipments/#{shipment_id}/deliver", headers: headers(admin)
    expect(response).to have_http_status(:ok)
    expect(order.reload.status).to eq('shipped')
    expect(order.shipment.reload.status).to eq('delivered')
    expect(order.shipment.tracking_number).to eq('RESI-M8-001')
    expect(Notification.where(user: order.user, type: 'order_shipped').count).to eq(1)
  end

  it 'auto-completes only eligible shipped orders and is idempotent' do
    order, = order_for(user, payment_status: 'paid')
    order.update!(status: 'shipped', shipped_at: 8.days.ago)
    now = Time.current
    OrderCompletionService.call(now: now)
    OrderCompletionService.call(now: now)
    expect(order.reload.status).to eq('completed')
    expect(order.completed_at).to be_present
    expect(AuditLog.where(action: 'order_completed', resource_id: order.id.to_s).count).to eq(1)
    expect(Notification.where(user: order.user, type: 'order_completed').count).to eq(1)
    OrderCompletionService.call(now: now)
    expect(Notification.where(user: order.user, type: 'order_completed').count).to eq(1)
  end

  it 'rolls back cancellation when reservation data is inconsistent' do
    customer = user
    admin = user(role: 'admin')
    order, product, = order_for(customer)
    post "/customer/orders/#{order.id}/cancellation-requests", params: { reason: 'Tes rollback' }, headers: headers(customer), as: :json
    cancellation_id = JSON.parse(response.body).dig('data', 'cancellation_request', 'id')
    product.update!(reserved_stock: 0)
    post "/admin/cancellation-requests/#{cancellation_id}/approve", headers: headers(admin)
    expect(response).to have_http_status(:unprocessable_content)
    expect(order.reload.status).to eq('awaiting_payment')
    expect(order.cancellation_requests.first.reload.status).to eq('pending')
    expect(InventoryMovement.where(order: order, movement_type: 'reservation_release')).to be_empty
  end

  it 'rolls back cancellation approval when the audit log cannot be created' do
    customer = user
    admin = user(role: 'admin')
    order, product, payment = order_for(customer)
    post "/customer/orders/#{order.id}/cancellation-requests", params: { reason: 'Tes audit rollback' }, headers: headers(customer), as: :json
    expect(response).to have_http_status(:created)
    cancellation = order.cancellation_requests.first
    failure = ActiveRecord::StatementInvalid.new('audit log write failed')

    allow(AuditLog).to receive(:create!).and_raise(failure)

    expect {
      CancellationService.approve!(
        id: cancellation.id,
        admin: admin,
        request: instance_double(ActionDispatch::Request, remote_ip: '198.51.100.11', user_agent: 'RSpec')
      )
    }.to raise_error(ActiveRecord::StatementInvalid)

    expect(order.reload.status).to eq('awaiting_payment')
    expect(cancellation.reload.status).to eq('pending')
    expect(payment.reload.status).to eq('pending')
    expect(product.reload.reserved_stock).to eq(1)
    expect(order.inventory_reservations.first.reload.status).to eq('reserved')
    expect(AuditLog.where(action: 'cancellation_approved', resource_id: cancellation.id.to_s)).to be_empty
  end

  it 'rolls back cancellation approval, reservation release, and audit when notification insertion fails' do
    customer = user
    admin = user(role: 'admin')
    order, product, = order_for(customer)
    post "/customer/orders/#{order.id}/cancellation-requests", params: { reason: 'Notification rollback' }, headers: headers(customer), as: :json
    cancellation = order.cancellation_requests.sole
    failure = ActiveRecord::StatementInvalid.new('notification insert failed')
    allow(Notification).to receive(:insert_all).and_raise(failure)

    expect do
      CancellationService.approve!(id: cancellation.id, admin:, request: instance_double(ActionDispatch::Request, remote_ip: '198.51.100.14', user_agent: 'RSpec'))
    end.to raise_error(failure)

    expect(cancellation.reload.status).to eq('pending')
    expect(order.reload.status).to eq('awaiting_payment')
    expect(order.payment.reload.status).to eq('pending')
    expect(product.reload.reserved_stock).to eq(1)
    expect(order.inventory_reservations.sole.status).to eq('reserved')
    expect(AuditLog.where(action: 'cancellation_approved', resource_id: cancellation.id.to_s)).to be_empty
    expect(Notification.where(user: customer)).to be_empty
  end

  it 'rolls back shipment creation when the audit log cannot be created' do
    admin = user(role: 'admin')
    order, = order_for(user, payment_status: 'paid')
    failure = ActiveRecord::StatementInvalid.new('audit log write failed')

    allow(AuditLog).to receive(:create!).and_raise(failure)

    expect {
      ShipmentService.create!(
        order_id: order.id,
        admin: admin,
        request: instance_double(ActionDispatch::Request, remote_ip: '198.51.100.12', user_agent: 'RSpec')
      )
    }.to raise_error(ActiveRecord::StatementInvalid)

    expect(order.reload.status).to eq('processing')
    expect(order.reload.shipment).to be_nil
    expect(AuditLog.where(action: 'shipment_created', resource_id: order.id.to_s)).to be_empty
  end

  it 'rolls back automatic order completion when the audit log cannot be created' do
    order, = order_for(user, payment_status: 'paid')
    order.update!(status: 'shipped', shipped_at: 8.days.ago)
    failure = ActiveRecord::StatementInvalid.new('audit log write failed')

    allow(AuditLog).to receive(:create!).and_raise(failure)

    expect {
      OrderCompletionService.call(now: Time.current)
    }.to raise_error(ActiveRecord::StatementInvalid)

    expect(order.reload.status).to eq('shipped')
    expect(order.completed_at).to be_nil
    expect(AuditLog.where(action: 'order_completed', resource_id: order.id.to_s)).to be_empty
  end

  it 'rolls back shipment and completion transitions when notification insertion fails' do
    admin = user(role: 'admin')
    order, = order_for(user, payment_status: 'paid')
    shipment = ShipmentService.create!(order_id: order.id, admin:, request: instance_double(ActionDispatch::Request, remote_ip: '198.51.100.15', user_agent: 'RSpec'))
    ShipmentService.pack!(id: shipment.id, admin:, request: instance_double(ActionDispatch::Request, remote_ip: '198.51.100.15', user_agent: 'RSpec'))
    failure = ActiveRecord::StatementInvalid.new('notification insert failed')
    allow(Notification).to receive(:insert_all).and_raise(failure)

    expect do
      ShipmentService.ship!(id: shipment.id, tracking_number: 'TRACK-NOTIF', admin:, request: instance_double(ActionDispatch::Request, remote_ip: '198.51.100.15', user_agent: 'RSpec'))
    end.to raise_error(failure)
    expect(shipment.reload.status).to eq('packed')
    expect(order.reload.status).to eq('processing')
    expect(AuditLog.where(action: 'shipment_shipped', resource_id: shipment.id.to_s)).to be_empty
    expect(Notification.where(user: order.user)).to be_empty

    shipment.update!(status: 'shipped', shipped_at: 8.days.ago)
    order.update!(status: 'shipped', shipped_at: shipment.shipped_at)
    expect { OrderCompletionService.call(now: Time.current) }.to raise_error(failure)
    expect(order.reload.status).to eq('shipped')
    expect(AuditLog.where(action: 'order_completed', resource_id: order.id.to_s)).to be_empty
    expect(Notification.where(user: order.user)).to be_empty
  end
end
