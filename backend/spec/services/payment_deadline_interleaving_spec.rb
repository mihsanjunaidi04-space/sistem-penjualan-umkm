require 'rails_helper'
require 'timeout'

RSpec.describe 'Payment deadline SQLite interleavings', use_transactional_fixtures: false do
  def user(role:, suffix: SecureRandom.hex(4))
    User.create!(name: "Lifecycle #{suffix}", email: "lifecycle-#{suffix}@example.com", password: 'password123', role: role)
  end

  def payment_case(deadline: 1.hour.ago)
    suffix = SecureRandom.hex(4)
    customer = user(role: 'customer', suffix:)
    admin = user(role: 'admin', suffix: "admin-#{suffix}")
    category = Category.create!(name: "Lifecycle #{suffix}", slug: "lifecycle-#{suffix}")
    product = Product.create!(category:, name: "Product #{suffix}", slug: "product-#{suffix}", sku: "LIFE-#{suffix}", price: 20_000, stock_on_hand: 2, reserved_stock: 1, is_active: true)
    shipping_method = ShippingMethod.create!(name: "Shipping #{suffix}", estimated_days: 2, cost: 0, is_active: true)
    order = Order.create!(order_number: "LIFE-#{suffix}", user: customer, shipping_method:, status: 'awaiting_payment', subtotal: 20_000, discount_amount: 0, shipping_cost: 0, total_amount: 20_000, payment_deadline_at: deadline, created_at: deadline - 13.hours, updated_at: deadline - 13.hours)
    OrderItem.create!(order:, product:, product_name_snapshot: product.name, sku_snapshot: product.sku, unit_price: 20_000, quantity: 1, subtotal: 20_000)
    reservation = InventoryReservation.create!(order:, product:, quantity: 1, status: 'reserved', expires_at: deadline)
    payment = Payment.create!(order:, payment_method: 'manual_transfer', amount: 20_000, status: 'waiting_verification')
    proof = PaymentProof.create!(payment:, storage_key: "test/#{suffix}", original_filename: 'proof.png', mime_type: 'image/png', file_size: 10, uploaded_at: deadline - 1.minute, status: 'submitted')
    voucher = Voucher.create!(code: "LIFE-#{suffix}", discount_type: 'fixed', discount_value: 100)
    order.update!(discount_amount: 100, total_amount: 19_900, voucher_code_snapshot: voucher.code)
    payment.update!(amount: 19_900)
    redemption = VoucherRedemption.create!(voucher:, user: customer, order:, status: 'reserved', reserved_at: Time.current)
    @cleanup_ids = { user_ids: [ customer.id, admin.id ], category_id: category.id, product_id: product.id, shipping_method_id: shipping_method.id, order_id: order.id, payment_id: payment.id, proof_id: proof.id, reservation_id: reservation.id, voucher_id: voucher.id, redemption_id: redemption.id }
    [ customer, admin, order, product, payment, proof, reservation ]
  end

  def run_locked_interleaving(winner:, contender:)
    writer_has_changed_data = Queue.new
    release_writer = Queue.new
    contender_is_busy = Queue.new
    release_busy_handler = Queue.new
    identities = Queue.new
    results = Queue.new
    winner_thread = nil
    contender_thread = nil
    contender_busy_started = false

    allow(InventoryMovement).to receive(:create!).and_wrap_original do |original, *args, **kwargs, &block|
      result = original.call(*args, **kwargs, &block)
      if Thread.current == winner_thread
        writer_has_changed_data << true
        release_writer.pop
      end
      result
    end

    winner_thread = Thread.new do
      ActiveRecord::Base.connection_pool.with_connection do |connection|
        identities << [ :winner, connection.object_id, connection.raw_connection.object_id ]
        results << [ :winner, winner.call ]
      end
    rescue StandardError => error
      results << [ :winner, error ]
    end

    Timeout.timeout(10) { writer_has_changed_data.pop }

    contender_thread = Thread.new do
      ActiveRecord::Base.connection_pool.with_connection do |connection|
        identities << [ :contender, connection.object_id, connection.raw_connection.object_id ]
        raw = connection.raw_connection
        first_busy = true
        raw.busy_handler do |_retry_count|
          if first_busy
            first_busy = false
            contender_busy_started = true
            contender_is_busy << true
            release_busy_handler.pop == :resume
          else
            true
          end
        end
        begin
          results << [ :contender, contender.call ]
        ensure
          raw.busy_timeout = 5_000
        end
      end
    rescue StandardError => error
      contender_is_busy << error unless contender_busy_started
      results << [ :contender, error ]
    end

    contender_state = begin
      Timeout.timeout(10) { contender_is_busy.pop }
    rescue Timeout::Error
      finished = results.pop(true) rescue nil
      raise "Contender did not hit SQLite busy handler; state=#{contender_thread.status.inspect}, identities=#{identities.size}, pool=#{ActiveRecord::Base.connection_pool.stat.inspect}, result=#{finished.inspect}"
    end
    raise contender_state if contender_state.is_a?(Exception)
    connection_ids = 2.times.to_h do
      name, adapter_id, raw_id = Timeout.timeout(10) { identities.pop }
      [ name, [ adapter_id, raw_id ] ]
    end
    expect(connection_ids.fetch(:winner)).not_to eq(connection_ids.fetch(:contender))

    release_writer << true
    winner_thread.join(10)
    expect(winner_thread).not_to be_alive
    release_busy_handler << :resume
    contender_thread.join(10)
    expect(contender_thread).not_to be_alive

    outcomes = 2.times.to_h do
      name, result = Timeout.timeout(10) { results.pop }
      [ name, result ]
    end
    raise outcomes.fetch(:winner) if outcomes.fetch(:winner).is_a?(Exception)
    outcomes
  ensure
    release_writer << true if winner_thread&.alive?
    release_busy_handler << :resume if contender_thread&.alive?
    winner_thread&.join
    contender_thread&.join
  end

  after do
    next unless @cleanup_ids

    order_id = @cleanup_ids[:order_id]
    payment_id = @cleanup_ids[:payment_id]
    Notification.where(user_id: @cleanup_ids[:user_ids]).delete_all
    PaymentVerificationEvent.where(payment_id:).delete_all
    AuditLog.where(user_id: @cleanup_ids[:user_ids]).delete_all
    AuditLog.where(resource_type: 'Payment', resource_id: payment_id.to_s).delete_all
    AuditLog.where(resource_type: 'CancellationRequest', resource_id: CancellationRequest.where(order_id:).select(:id).map(&:to_s)).delete_all
    CancellationRequest.where(order_id:).delete_all
    InventoryMovement.where(order_id:).delete_all
    VoucherRedemption.where(order_id:).delete_all
    VoucherRedemption.where(id: @cleanup_ids[:redemption_id]).delete_all
    InventoryReservation.where(order_id:).delete_all
    PaymentProof.where(payment_id:).delete_all
    Payment.where(id: payment_id).delete_all
    OrderItem.where(order_id:).delete_all
    Order.where(id: order_id).delete_all
    Voucher.where(id: @cleanup_ids[:voucher_id]).delete_all
    Product.where(id: @cleanup_ids[:product_id]).delete_all
    Category.where(id: @cleanup_ids[:category_id]).delete_all
    ShippingMethod.where(id: @cleanup_ids[:shipping_method_id]).delete_all
    User.where(id: @cleanup_ids[:user_ids]).delete_all
  end

  uses_transaction 'serializes late approval before expiry and converts the reservation once'
  it 'serializes late approval before expiry and converts the reservation once' do
    _customer, admin, order, product, payment, _proof, reservation = payment_case
    result = run_locked_interleaving(
      winner: -> { PaymentApprovalService.approve!(payment_id: payment.id, admin:, request: instance_double(ActionDispatch::Request, remote_ip: '198.51.100.10', user_agent: 'RSpec')) },
      contender: -> { InventoryReservationExpiryService.call(now: Time.current) }
    )

    expect(result[:contender]).to include(order.id)
    expect(payment.reload.status).to eq('paid')
    expect(order.reload.status).to eq('processing')
    expect(reservation.reload.status).to eq('converted')
    expect(product.reload).to have_attributes(stock_on_hand: 1, reserved_stock: 0)
    expect(InventoryMovement.where(order: order, movement_type: 'stock_out').count).to eq(1)
    expect(InventoryMovement.where(order: order, movement_type: 'reservation_release')).to be_empty
    expect(order.voucher_redemption.reload.status).to eq('used')
    expect(Notification.where(user: order.user, type: 'payment_approved').count).to eq(1)
    expect(Notification.where(user: order.user, type: 'payment_expired')).to be_empty
  end

  uses_transaction 'serializes approval before rejection so only one payment decision commits'
  it 'serializes approval before rejection so only one payment decision commits' do
    _customer, admin, order, product, payment, proof, reservation = payment_case(deadline: 1.hour.from_now)
    result = run_locked_interleaving(
      winner: -> { PaymentApprovalService.approve!(payment_id: payment.id, admin:, request: instance_double(ActionDispatch::Request, remote_ip: '198.51.100.10', user_agent: 'RSpec')) },
      contender: -> { PaymentApprovalService.reject!(payment_id: payment.id, admin:, reason: 'Tidak sesuai', request: instance_double(ActionDispatch::Request, remote_ip: '198.51.100.10', user_agent: 'RSpec')) }
    )

    expect(result[:contender]).to be_a(PaymentApprovalService::Error)
    expect(payment.reload.status).to eq('paid')
    expect(order.reload.status).to eq('processing')
    expect(proof.reload.status).to eq('approved')
    expect(reservation.reload.status).to eq('converted')
    expect(product.reload).to have_attributes(stock_on_hand: 1, reserved_stock: 0)
    expect(PaymentVerificationEvent.where(payment:, decision: 'approved').count).to eq(1)
    expect(PaymentVerificationEvent.where(payment:, decision: 'rejected')).to be_empty
    expect(order.voucher_redemption.reload.status).to eq('used')
    expect(Notification.where(user: order.user, type: 'payment_approved').count).to eq(1)
    expect(Notification.where(user: order.user, type: 'payment_rejected')).to be_empty
  end

  uses_transaction 'serializes late rejection before expiry so the reservation is released once'
  it 'serializes late rejection before expiry so the reservation is released once' do
    _customer, admin, order, product, payment, proof, reservation = payment_case
    result = run_locked_interleaving(
      winner: -> { PaymentApprovalService.reject!(payment_id: payment.id, admin:, reason: 'Dana tidak diterima', request: instance_double(ActionDispatch::Request, remote_ip: '198.51.100.10', user_agent: 'RSpec')) },
      contender: -> { InventoryReservationExpiryService.call(now: Time.current) }
    )

    expect(result[:contender]).to include(order.id)
    expect(payment.reload.status).to eq('expired')
    expect(order.reload.status).to eq('cancelled')
    expect(proof.reload.status).to eq('rejected')
    expect(reservation.reload.status).to eq('released')
    expect(product.reload).to have_attributes(stock_on_hand: 2, reserved_stock: 0)
    expect(InventoryMovement.where(order: order, movement_type: 'reservation_release').count).to eq(1)
    expect(PaymentVerificationEvent.where(payment:, decision: 'rejected').count).to eq(1)
    expect(AuditLog.where(action: 'payment_rejected_after_deadline', resource_id: payment.id.to_s).count).to eq(1)
    expect(order.voucher_redemption.reload.status).to eq('released')
    expect(Notification.where(user: order.user, type: 'payment_expired').count).to eq(1)
    expect(Notification.where(user: order.user, type: 'payment_rejected')).to be_empty
  end

  uses_transaction 'serializes cancellation approval before payment approval'
  it 'serializes cancellation approval before payment approval' do
    customer, admin, order, product, payment, proof, reservation = payment_case(deadline: 1.hour.from_now)
    cancellation = CancellationRequest.create!(order:, requested_by: customer, reason: 'Berubah pikiran', status: 'pending')
    result = run_locked_interleaving(
      winner: -> { CancellationService.approve!(id: cancellation.id, admin:, request: instance_double(ActionDispatch::Request, remote_ip: '198.51.100.10', user_agent: 'RSpec')) },
      contender: -> { PaymentApprovalService.approve!(payment_id: payment.id, admin:, request: instance_double(ActionDispatch::Request, remote_ip: '198.51.100.10', user_agent: 'RSpec')) }
    )

    expect(result[:contender]).to be_a(PaymentApprovalService::Error)
    expect(cancellation.reload.status).to eq('approved')
    expect(payment.reload.status).to eq('rejected')
    expect(order.reload.status).to eq('cancelled')
    expect(proof.reload.status).to eq('rejected')
    expect(reservation.reload.status).to eq('released')
    expect(product.reload).to have_attributes(stock_on_hand: 2, reserved_stock: 0)
    expect(InventoryMovement.where(order: order, movement_type: 'reservation_release').count).to eq(1)
    expect(InventoryMovement.where(order: order, movement_type: 'stock_out')).to be_empty
    expect(order.voucher_redemption.reload.status).to eq('released')
    expect(Notification.where(user: customer, type: 'order_cancelled').count).to eq(1)
    expect(Notification.where(user: customer, type: 'payment_approved')).to be_empty
  end
end
