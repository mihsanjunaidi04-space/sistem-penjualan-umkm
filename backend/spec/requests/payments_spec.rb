require 'rails_helper'
require 'tmpdir'
require 'pathname'

RSpec.describe 'Manual transfer payment API', type: :request do
  around do |example|
    Dir.mktmpdir('payment-proof-upload-') do |dir|
      @tmp_root = Pathname.new(dir)
      original_env = ENV['PAYMENT_PROOF_TEST_ROOT']
      ENV['PAYMENT_PROOF_TEST_ROOT'] = @tmp_root.to_s
      example.run
    ensure
      ENV['PAYMENT_PROOF_TEST_ROOT'] = original_env
    end
  end

  let(:root) { @tmp_root }

  def user(role: 'customer', suffix: SecureRandom.hex(4))
    User.create!(name: "Payment User #{suffix}", email: "payment-#{suffix}@example.com", password: 'password123', role: role)
  end

  def headers(record)
    { 'Authorization' => "Bearer #{JwtService.encode({ user_id: record.id, role: record.role })}" }
  end

  def order_for(customer)
    category = Category.create!(name: "Payment Cat #{SecureRandom.hex(3)}", slug: "payment-cat-#{SecureRandom.hex(3)}")
    product = Product.create!(category: category, name: 'Payment product', slug: "payment-product-#{SecureRandom.hex(3)}", sku: "PAY-#{SecureRandom.hex(3)}", price: 50_000, stock_on_hand: 3, reserved_stock: 1, is_active: true)
    method = ShippingMethod.create!(name: "Payment ship #{SecureRandom.hex(3)}", estimated_days: 2, cost: 0, is_active: true)
    order = Order.create!(order_number: "PAY-#{SecureRandom.hex(5)}", user: customer, shipping_method: method, status: 'awaiting_payment', subtotal: 50_000, shipping_cost: 0, total_amount: 50_000, payment_deadline_at: 12.hours.from_now)
    OrderItem.create!(order: order, product: product, product_name_snapshot: product.name, sku_snapshot: product.sku, unit_price: 50_000, quantity: 1, subtotal: 50_000)
    InventoryReservation.create!(order: order, product: product, quantity: 1, status: 'reserved', expires_at: order.payment_deadline_at)
    payment = Payment.create!(order: order, payment_method: 'manual_transfer', amount: 50_000, status: 'pending')
    [ order, product, payment ]
  end

  def png_upload(name = 'proof.png')
    fixture = Rails.root.join('tmp', "#{SecureRandom.hex}.png")
    File.binwrite(fixture, "\x89PNG\r\n\x1a\n".b + ('0' * 100))
    Rack::Test::UploadedFile.new(fixture, 'image/png', original_filename: name)
  end

  it 'validates upload, preserves ownership, and exposes no public proof URL' do
    customer = user
    owner, = order_for(customer)
    other = user
    post "/customer/orders/#{owner.id}/payment-proof", params: { proof: png_upload }, headers: headers(other)
    expect(response).to have_http_status(:not_found)
    post "/customer/orders/#{owner.id}/payment-proof", params: { proof: png_upload('proof.txt') }, headers: headers(customer)
    expect(response).to have_http_status(:unprocessable_content)
    post "/customer/orders/#{owner.id}/payment-proof", params: { proof: png_upload }, headers: headers(customer)
    expect(response).to have_http_status(:created)
    expect(owner.payment.reload.status).to eq('waiting_verification')
    expect(JSON.parse(response.body).dig('data', 'payment', 'proofs', 0, 'url')).to be_nil
    file = PrivatePaymentProofStorage.open(owner.payment.payment_proofs.first.storage_key, root: root)
    expect(File.dirname(file.path.to_s)).to eq(root.to_s)
    file.close
  end

  it 'ignores client-controlled root parameter and stores at test root' do
    customer = user
    owner, = order_for(customer)
    foreign_root = Dir.mktmpdir('foreign-root-')
    begin
      post "/customer/orders/#{owner.id}/payment-proof",
        params: { proof: png_upload, root: foreign_root },
        headers: headers(customer)
      expect(response).to have_http_status(:created)
      proof = owner.payment.payment_proofs.first
      expect(File.exist?(File.join(foreign_root, proof.storage_key))).to be false
      expect(File.exist?(File.join(root.to_s, proof.storage_key))).to be true
    ensure
      FileUtils.remove_entry(foreign_root) if foreign_root && Dir.exist?(foreign_root)
    end
  end

  it 'allows admin approval once and converts reservations atomically' do
    customer = user
    admin = user(role: 'admin')
    order, product, payment = order_for(customer)
    post "/customer/orders/#{order.id}/payment-proof", params: { proof: png_upload }, headers: headers(customer)
    expect(response).to have_http_status(:created)
    post "/admin/payments/#{payment.id}/approve", headers: headers(admin)
    expect(response).to have_http_status(:ok)
    expect(payment.reload.status).to eq('paid')
    expect(order.reload.status).to eq('processing')
    expect(product.reload).to have_attributes(stock_on_hand: 2, reserved_stock: 0)
    expect(order.inventory_reservations.first.reload.status).to eq('converted')
    expect(InventoryMovement.where(order: order, movement_type: 'stock_out').count).to eq(1)
    expect(AuditLog.where(action: 'payment_approved', resource_id: payment.id.to_s).count).to eq(1)
    expect(Notification.where(user: customer, type: 'payment_approved').count).to eq(1)
    post "/admin/payments/#{payment.id}/approve", headers: headers(admin)
    expect(response).to have_http_status(:unprocessable_content)
    expect(product.reload.stock_on_hand).to eq(2)
  end

  it 'uses a reserved voucher after its configuration changes post-checkout' do
    customer = user
    admin = user(role: 'admin')
    order, _product, payment = order_for(customer)
    voucher = Voucher.create!(code: "SNAPSHOT-#{SecureRandom.hex(3)}", discount_type: 'fixed', discount_value: 5_000)
    order.update!(discount_amount: 5_000, voucher_code_snapshot: voucher.code, total_amount: 45_000)
    payment.update!(amount: 45_000)
    redemption = VoucherRedemption.create!(voucher:, user: customer, order:, status: 'reserved', reserved_at: Time.current)
    post "/customer/orders/#{order.id}/payment-proof", params: { proof: png_upload }, headers: headers(customer)
    voucher.update!(discount_value: 15_000, minimum_purchase: 100_000, is_active: false)

    post "/admin/payments/#{payment.id}/approve", headers: headers(admin)

    expect(response).to have_http_status(:ok)
    expect(redemption.reload.status).to eq('used')
    expect(order.reload).to have_attributes(discount_amount: 5_000, voucher_code_snapshot: voucher.code, total_amount: 45_000)
    expect(payment.reload).to have_attributes(status: 'paid', amount: 45_000)
  end

  it 'rejects with reason and permits resubmission before deadline' do
    customer = user
    admin = user(role: 'admin')
    order, = order_for(customer)
    original_deadline = order.payment_deadline_at
    post "/customer/orders/#{order.id}/payment-proof", params: { proof: png_upload }, headers: headers(customer)
    post "/admin/payments/#{order.payment.id}/reject", params: { reason: 'Nominal tidak terbaca' }, headers: headers(admin), as: :json
    expect(response).to have_http_status(:ok)
    expect(order.payment.reload.status).to eq('rejected')
    expect(order.reload.status).to eq('awaiting_payment')
    expect(order.payment_deadline_at).to eq(original_deadline)
    post "/customer/orders/#{order.id}/payment-proof", params: { proof: png_upload('retry.png') }, headers: headers(customer)
    expect(response).to have_http_status(:created)
    expect(order.payment.reload.status).to eq('waiting_verification')
    expect(order.payment.verification_events.count).to eq(1)
    expect(order.reload.payment_deadline_at).to eq(original_deadline)
    post "/admin/payments/#{order.payment.id}/reject", params: { reason: 'Bukti kedua tidak sesuai' }, headers: headers(admin), as: :json
    expect(response).to have_http_status(:ok)
    expect(Notification.where(user: customer, type: 'payment_rejected').count).to eq(2)
    expect(Notification.where(user: customer, type: 'payment_rejected').pluck(:event_key).uniq.length).to eq(2)
  end

  it 'accepts proof uploaded exactly at the deadline and allows approval after it' do
    customer = user
    admin = user(role: 'admin')
    order, product, payment = order_for(customer)
    deadline = order.payment_deadline_at.change(usec: 0)
    order.update_columns(payment_deadline_at: deadline)
    deadline = order.reload.payment_deadline_at

    travel_to(deadline) do
      post "/customer/orders/#{order.id}/payment-proof", params: { proof: png_upload }, headers: headers(customer)
      expect(response).to have_http_status(:created)
      expect(payment.payment_proofs.sole.uploaded_at).to eq(deadline)
    end

    travel_to(deadline + 2.hours) do
      post "/admin/payments/#{payment.id}/approve", headers: headers(admin)
      expect(response).to have_http_status(:ok)
    end

    expect(payment.reload.status).to eq('paid')
    expect(order.reload.status).to eq('processing')
    expect(product.reload).to have_attributes(stock_on_hand: 2, reserved_stock: 0)
    expect(order.inventory_reservations.sole.status).to eq('converted')
  end

  it 'keeps a timely submitted proof and reservation pending after the upload deadline' do
    customer = user
    order, product, payment = order_for(customer)
    post "/customer/orders/#{order.id}/payment-proof", params: { proof: png_upload }, headers: headers(customer)
    deadline = order.payment_deadline_at

    InventoryReservationExpiryService.call(now: deadline + 1.second)

    expect(payment.reload.status).to eq('waiting_verification')
    expect(order.reload.status).to eq('awaiting_payment')
    expect(order.inventory_reservations.sole.status).to eq('reserved')
    expect(product.reload.reserved_stock).to eq(1)
  end

  it 'expires and releases the entire order atomically when proof is rejected after deadline' do
    customer = user
    admin = user(role: 'admin')
    order, product, payment = order_for(customer)
    post "/customer/orders/#{order.id}/payment-proof", params: { proof: png_upload }, headers: headers(customer)
    proof = payment.payment_proofs.sole
    voucher = Voucher.create!(code: "LATE-#{SecureRandom.hex(3).upcase}", discount_type: 'fixed', discount_value: 100)
    redemption = VoucherRedemption.create!(voucher: voucher, user: customer, order: order, status: 'reserved', reserved_at: Time.current)

    travel_to(order.payment_deadline_at + 1.second) do
      post "/admin/payments/#{payment.id}/reject", params: { reason: 'Dana tidak diterima' }, headers: headers(admin), as: :json
      expect(response).to have_http_status(:ok)
    end

    expect(payment.reload.status).to eq('expired')
    expect(order.reload).to have_attributes(status: 'cancelled', cancelled_at: be_present)
    expect(proof.reload.status).to eq('rejected')
    expect(order.inventory_reservations.sole.status).to eq('released')
    expect(product.reload.reserved_stock).to eq(0)
    expect(redemption.reload.status).to eq('released')
    expect(InventoryMovement.where(order: order, movement_type: 'reservation_release').count).to eq(1)
    expect(PaymentVerificationEvent.where(payment: payment, decision: 'rejected').count).to eq(1)
    expect(AuditLog.where(action: 'payment_rejected_after_deadline', resource_id: payment.id.to_s).count).to eq(1)
    expect(Notification.where(user: customer, type: 'payment_expired').count).to eq(1)
    expect(Notification.where(user: customer, type: 'payment_rejected')).to be_empty
  end

  it 'rolls back late rejection when verification event creation fails' do
    customer = user
    admin = user(role: 'admin')
    order, product, payment = order_for(customer)
    post "/customer/orders/#{order.id}/payment-proof", params: { proof: png_upload }, headers: headers(customer)
    proof = payment.payment_proofs.sole
    failure = ActiveRecord::StatementInvalid.new('injected verification event failure')
    allow(PaymentVerificationEvent).to receive(:create!).and_raise(failure)

    expect do
      travel_to(order.payment_deadline_at + 1.second) do
        PaymentApprovalService.reject!(payment_id: payment.id, admin: admin, reason: 'Tidak sesuai', request: instance_double(ActionDispatch::Request, remote_ip: '198.51.100.10', user_agent: 'RSpec'))
      end
    end.to raise_error(failure)

    expect(payment.reload.status).to eq('waiting_verification')
    expect(order.reload.status).to eq('awaiting_payment')
    expect(proof.reload.status).to eq('submitted')
    expect(order.inventory_reservations.sole.status).to eq('reserved')
    expect(product.reload.reserved_stock).to eq(1)
    expect(InventoryMovement.where(order: order, movement_type: 'reservation_release')).to be_empty
    expect(AuditLog.where(resource_type: 'Payment', resource_id: payment.id.to_s).where(action: 'payment_rejected_after_deadline')).to be_empty
  end

  it 'rolls back late rejection when audit log creation fails' do
    customer = user
    admin = user(role: 'admin')
    order, product, payment = order_for(customer)
    post "/customer/orders/#{order.id}/payment-proof", params: { proof: png_upload }, headers: headers(customer)
    proof = payment.payment_proofs.sole
    failure = ActiveRecord::StatementInvalid.new('injected audit log failure')
    allow(AuditLog).to receive(:create!).and_raise(failure)

    expect do
      travel_to(order.payment_deadline_at + 1.second) do
        PaymentApprovalService.reject!(payment_id: payment.id, admin: admin, reason: 'Tidak sesuai', request: instance_double(ActionDispatch::Request, remote_ip: '198.51.100.10', user_agent: 'RSpec'))
      end
    end.to raise_error(failure)

    expect(payment.reload.status).to eq('waiting_verification')
    expect(order.reload.status).to eq('awaiting_payment')
    expect(proof.reload.status).to eq('submitted')
    expect(order.inventory_reservations.sole.status).to eq('reserved')
    expect(product.reload.reserved_stock).to eq(1)
    expect(PaymentVerificationEvent.where(payment: payment, decision: 'rejected')).to be_empty
  end

  it 'rolls back late rejection, released reservations, audit, and verification event when notification insertion fails' do
    customer = user
    admin = user(role: 'admin')
    order, product, payment = order_for(customer)
    post "/customer/orders/#{order.id}/payment-proof", params: { proof: png_upload }, headers: headers(customer)
    proof = payment.payment_proofs.sole
    failure = ActiveRecord::StatementInvalid.new('injected notification insert failure')
    allow(Notification).to receive(:insert_all).and_raise(failure)

    expect do
      travel_to(order.payment_deadline_at + 1.second) do
        PaymentApprovalService.reject!(payment_id: payment.id, admin:, reason: 'Dana tidak sesuai', request: instance_double(ActionDispatch::Request, remote_ip: '198.51.100.21', user_agent: 'RSpec'))
      end
    end.to raise_error(failure)

    expect(payment.reload.status).to eq('waiting_verification')
    expect(order.reload.status).to eq('awaiting_payment')
    expect(proof.reload.status).to eq('submitted')
    expect(order.inventory_reservations.sole.status).to eq('reserved')
    expect(product.reload.reserved_stock).to eq(1)
    expect(InventoryMovement.where(order: order, movement_type: 'reservation_release')).to be_empty
    expect(PaymentVerificationEvent.where(payment: payment, decision: 'rejected')).to be_empty
    expect(AuditLog.where(action: 'payment_rejected_after_deadline', resource_id: payment.id.to_s)).to be_empty
    expect(Notification.where(user: customer)).to be_empty
  end

  it 'rejects a proof upload after the original deadline' do
    customer = user
    order, = order_for(customer)

    travel_to(order.payment_deadline_at + 1.second) do
      post "/customer/orders/#{order.id}/payment-proof", params: { proof: png_upload }, headers: headers(customer)
    end

    expect(response).to have_http_status(:unprocessable_content)
    expect(JSON.parse(response.body).dig('error', 'code')).to eq('PAYMENT_DEADLINE_PASSED')
    expect(order.payment.payment_proofs).to be_empty
  end

  it 'expires a timely rejected proof when its original deadline later passes' do
    customer = user
    admin = user(role: 'admin')
    order, product, payment = order_for(customer)
    post "/customer/orders/#{order.id}/payment-proof", params: { proof: png_upload }, headers: headers(customer)
    original_deadline = order.reload.payment_deadline_at
    post "/admin/payments/#{payment.id}/reject", params: { reason: 'Bukti tidak sesuai' }, headers: headers(admin), as: :json
    expect(response).to have_http_status(:ok)
    expect(payment.reload.status).to eq('rejected')
    expect(order.reload.status).to eq('awaiting_payment')

    InventoryReservationExpiryService.call(now: original_deadline + 1.second)

    expect(payment.reload.status).to eq('expired')
    expect(order.reload.status).to eq('cancelled')
    expect(order.inventory_reservations.sole.status).to eq('released')
    expect(product.reload.reserved_stock).to eq(0)
    expect(InventoryMovement.where(order: order, movement_type: 'reservation_release').count).to eq(1)
    expect(Notification.where(user: customer, type: 'payment_expired').count).to eq(1)
    InventoryReservationExpiryService.call(now: original_deadline + 2.seconds)
    expect(Notification.where(user: customer, type: 'payment_expired').count).to eq(1)
  end

  it 'rolls back approval, verification event, and audit when notification insertion fails' do
    customer = user
    admin = user(role: 'admin')
    order, product, payment = order_for(customer)
    post "/customer/orders/#{order.id}/payment-proof", params: { proof: png_upload }, headers: headers(customer)
    proof = payment.payment_proofs.sole
    failure = ActiveRecord::StatementInvalid.new('injected notification insert failure')
    allow(Notification).to receive(:insert_all).and_raise(failure)

    expect do
      PaymentApprovalService.approve!(payment_id: payment.id, admin: admin, request: instance_double(ActionDispatch::Request, remote_ip: '198.51.100.20', user_agent: 'RSpec'))
    end.to raise_error(failure)

    expect(payment.reload.status).to eq('waiting_verification')
    expect(order.reload.status).to eq('awaiting_payment')
    expect(proof.reload.status).to eq('submitted')
    expect(order.inventory_reservations.sole.status).to eq('reserved')
    expect(product.reload).to have_attributes(stock_on_hand: 3, reserved_stock: 1)
    expect(PaymentVerificationEvent.where(payment: payment)).to be_empty
    expect(AuditLog.where(action: 'payment_approved', resource_id: payment.id.to_s)).to be_empty
    expect(Notification.where(user: customer)).to be_empty
  end

  it 'rolls back late expiry and reservation release when notification insertion fails' do
    customer = user
    order, product, payment = order_for(customer)
    reservation = order.inventory_reservations.sole
    failure = ActiveRecord::StatementInvalid.new('injected notification insert failure')
    allow(Notification).to receive(:insert_all).and_raise(failure)

    expect do
      InventoryReservationExpiryService.call(now: order.payment_deadline_at + 1.second)
    end.to raise_error(failure)

    expect(payment.reload.status).to eq('pending')
    expect(order.reload.status).to eq('awaiting_payment')
    expect(reservation.reload.status).to eq('reserved')
    expect(product.reload.reserved_stock).to eq(1)
    expect(InventoryMovement.where(order: order, movement_type: 'reservation_release')).to be_empty
    expect(Notification.where(user: customer)).to be_empty
  end

  it 'does not expire a paid payment or release a reservation twice' do
    customer = user
    order, product, payment = order_for(customer)
    reservation = order.inventory_reservations.sole
    reservation.update!(expires_at: 1.second.ago)
    payment.update!(status: 'paid')

    InventoryReservationExpiryService.call(now: Time.current)

    expect(payment.reload.status).to eq('paid')
    expect(order.reload.status).to eq('awaiting_payment')
    expect(reservation.reload.status).to eq('reserved')
    expect(product.reload.reserved_stock).to eq(1)
    expect(InventoryMovement.where(order: order, movement_type: 'reservation_release')).to be_empty

    payment.update!(status: 'rejected')
    InventoryReservationExpiryService.call(now: Time.current)
    InventoryReservationExpiryService.call(now: Time.current)
    expect(reservation.reload.status).to eq('released')
    expect(InventoryMovement.where(order: order, movement_type: 'reservation_release').count).to eq(1)
  end

  it 'does not permit customer verification or access to another proof' do
    customer = user
    other = user
    order, = order_for(customer)
    post "/customer/orders/#{order.id}/payment-proof", params: { proof: png_upload }, headers: headers(customer)
    expect(order.payment.reload.status).to eq('waiting_verification')
    post "/admin/payments/#{order.payment.id}/approve", headers: headers(customer)
    expect(response).to have_http_status(:forbidden)
    proof_id = order.payment.payment_proofs.first.id
    get "/customer/orders/#{order.id}/payment-proofs/#{proof_id}", headers: headers(other)
    expect(response).to have_http_status(:not_found)
  end

  it 'serves a proof only to its owner or an authorized admin' do
    customer = user
    admin = user(role: 'admin')
    other = user
    order, = order_for(customer)
    post "/customer/orders/#{order.id}/payment-proof", params: { proof: png_upload }, headers: headers(customer)
    proof = order.payment.payment_proofs.first
    proof_id = proof.id

    get "/customer/orders/#{order.id}/payment-proofs/#{proof_id}", headers: headers(customer)
    expect(response).to have_http_status(:ok)

    get "/customer/orders/#{order.id}/payment-proofs/#{proof_id}", headers: headers(other)
    expect(response).to have_http_status(:not_found)

    get "/admin/payments/#{order.payment.id}/proofs/#{proof_id}", headers: headers(other)
    expect(response).to have_http_status(:forbidden)

    get "/admin/payments/#{order.payment.id}/proofs/#{proof_id}", headers: headers(admin)
    expect(response).to have_http_status(:ok)
  end

  it 'rolls back approval when inventory becomes inconsistent' do
    customer = user
    admin = user(role: 'admin')
    order, product, payment = order_for(customer)
    post "/customer/orders/#{order.id}/payment-proof", params: { proof: png_upload }, headers: headers(customer)
    product.update!(reserved_stock: 0)
    post "/admin/payments/#{payment.id}/approve", headers: headers(admin)
    expect(response).to have_http_status(:unprocessable_content)
    expect(payment.reload.status).to eq('waiting_verification')
    expect(order.reload.status).to eq('awaiting_payment')
    expect(order.inventory_reservations.first.reload.status).to eq('reserved')
    expect(InventoryMovement.where(order: order, movement_type: 'stock_out')).to be_empty
  end

  it 'rolls back payment approval when the audit log cannot be created' do
    customer = user
    admin = user(role: 'admin')
    order, product, payment = order_for(customer)
    post "/customer/orders/#{order.id}/payment-proof", params: { proof: png_upload }, headers: headers(customer)
    proof = payment.payment_proofs.first
    failure = ActiveRecord::StatementInvalid.new('audit log write failed')

    allow(AuditLog).to receive(:create!).and_raise(failure)

    expect {
      PaymentApprovalService.approve!(
        payment_id: payment.id,
        admin: admin,
        request: instance_double(ActionDispatch::Request, remote_ip: '198.51.100.10', user_agent: 'RSpec')
      )
    }.to raise_error(ActiveRecord::StatementInvalid)

    expect(payment.reload.status).to eq('waiting_verification')
    expect(order.reload.status).to eq('awaiting_payment')
    expect(product.reload).to have_attributes(stock_on_hand: 3, reserved_stock: 1)
    expect(proof.reload.status).to eq('submitted')
    expect(PaymentVerificationEvent.where(payment: payment)).to be_empty
    expect(AuditLog.where(action: 'payment_approved', resource_id: payment.id.to_s)).to be_empty
  end

  describe '#storage_root' do
    let(:temp_dir) { Dir.mktmpdir('storage-root-test-') }
    let(:controller_instance) { PaymentsController.new }

    after do
      FileUtils.remove_entry(temp_dir) if temp_dir && Dir.exist?(temp_dir)
    end

    it 'returns test root when Rails.env.test? and ENV is set' do
      original_env = ENV['PAYMENT_PROOF_TEST_ROOT']
      ENV['PAYMENT_PROOF_TEST_ROOT'] = temp_dir
      result = controller_instance.send(:storage_root)
      expect(result).to eq(Pathname.new(temp_dir))
    ensure
      ENV['PAYMENT_PROOF_TEST_ROOT'] = original_env
    end

    it 'returns nil when Rails.env is not test even if ENV is set' do
      original_env = ENV['PAYMENT_PROOF_TEST_ROOT']
      ENV['PAYMENT_PROOF_TEST_ROOT'] = temp_dir
      allow(Rails).to receive(:env).and_return(ActiveSupport::EnvironmentInquirer.new('production'))
      result = controller_instance.send(:storage_root)
      expect(result).to be_nil
    ensure
      ENV['PAYMENT_PROOF_TEST_ROOT'] = original_env
    end

    it 'returns nil when ENV is not set' do
      original_env = ENV['PAYMENT_PROOF_TEST_ROOT']
      ENV['PAYMENT_PROOF_TEST_ROOT'] = nil
      result = controller_instance.send(:storage_root)
      expect(result).to be_nil
    ensure
      ENV['PAYMENT_PROOF_TEST_ROOT'] = original_env
    end
  end
end
