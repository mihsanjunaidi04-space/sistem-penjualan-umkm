require "rails_helper"
require "timeout"

RSpec.describe NotificationEventService do
  after do
    next unless @concurrency_order

    Notification.where(user_id: @concurrency_order.user_id).delete_all
    Payment.where(order_id: @concurrency_order.id).delete_all
    Order.where(id: @concurrency_order.id).delete_all
    ShippingMethod.where(id: @concurrency_order.shipping_method_id).delete_all
    User.where(id: @concurrency_order.user_id).delete_all
  end

  def order_case(status: "awaiting_payment", payment_status: "pending")
    suffix = SecureRandom.hex(4)
    user = User.create!(name: "Notification #{suffix}", email: "notification-#{suffix}@example.com", password: "password123", role: "customer")
    shipping_method = ShippingMethod.create!(name: "Notification ship #{suffix}", estimated_days: 2, cost: 0, is_active: true)
    order = Order.create!(order_number: "NOTIF-#{suffix}", user:, shipping_method:, status:, subtotal: 10_000, total_amount: 10_000, payment_deadline_at: 12.hours.from_now, shipped_at: status.in?(%w[shipped completed]) ? 8.days.ago : nil, completed_at: status == "completed" ? Time.current : nil)
    payment = Payment.create!(order:, payment_method: "manual_transfer", amount: 10_000, status: payment_status)
    [ user, order, payment ]
  end

  def create_event(event_type:, source:)
    ActiveRecord::Base.transaction { described_class.call!(event_type:, source:) }
  end

  it "creates the seven allowlisted events from their persisted transition sources" do
    users = []
    created_user, created_order, = order_case
    users << created_user
    expect(create_event(event_type: "order_created", source: created_order).type).to eq("order_created")

    approved_user, approved_order, approved_payment = order_case(status: "processing", payment_status: "paid")
    users << approved_user
    approved_event = PaymentVerificationEvent.create!(payment: approved_payment, admin: User.create!(name: "Admin", email: "notification-admin-#{SecureRandom.hex(4)}@example.com", password: "password123", role: "admin"), decision: "approved")
    expect(create_event(event_type: "payment_approved", source: approved_event).data).to eq({ "order_id" => approved_order.id }.to_json)

    rejected_user, _rejected_order, rejected_payment = order_case(payment_status: "rejected")
    users << rejected_user
    rejected_event = PaymentVerificationEvent.create!(payment: rejected_payment, admin: approved_event.admin, decision: "rejected")
    expect(create_event(event_type: "payment_rejected", source: rejected_event).type).to eq("payment_rejected")

    expired_user, _expired_order, expired_payment = order_case(status: "cancelled", payment_status: "expired")
    users << expired_user
    expect(create_event(event_type: "payment_expired", source: expired_payment).type).to eq("payment_expired")

    cancelled_user, cancelled_order, = order_case(status: "cancelled", payment_status: "rejected")
    users << cancelled_user
    cancellation = CancellationRequest.create!(order: cancelled_order, requested_by: cancelled_order.user, reason: "Changed mind", status: "approved", reviewed_by: approved_event.admin, reviewed_at: Time.current)
    expect(create_event(event_type: "order_cancelled", source: cancellation).type).to eq("order_cancelled")

    shipped_user, shipped_order, = order_case(status: "shipped", payment_status: "paid")
    users << shipped_user
    shipment = Shipment.create!(order: shipped_order, shipping_method: shipped_order.shipping_method, recipient_name_snapshot: "Recipient", shipping_address_snapshot: "Address", status: "shipped", shipped_at: Time.current)
    expect(create_event(event_type: "order_shipped", source: shipment).type).to eq("order_shipped")

    completed_user, completed_order, = order_case(status: "completed", payment_status: "paid")
    users << completed_user
    expect(create_event(event_type: "order_completed", source: completed_order).type).to eq("order_completed")
    notifications = Notification.where(user_id: users.map(&:id))
    expect(notifications.count).to eq(7)
    expect(notifications.pluck(:event_key).uniq.length).to eq(7)
  end

  it "returns the existing notification for an identical event without adding a row" do
    user, order, = order_case
    first = create_event(event_type: "order_created", source: order)
    replay = create_event(event_type: "order_created", source: order)

    expect(replay.id).to eq(first.id)
    expect(Notification.where(user:).count).to eq(1)
  end

  it "shares one event identity between expiry and late rejection paths for the same payment" do
    _user, _order, payment = order_case(status: "cancelled", payment_status: "expired")

    expiry_job_event = create_event(event_type: "payment_expired", source: payment)
    late_rejection_event = create_event(event_type: "payment_expired", source: payment)

    expect(late_rejection_event.id).to eq(expiry_job_event.id)
    expect(late_rejection_event.event_key).to eq("v1:payment_expired:order:#{payment.order_id}:source:payment:#{payment.id}")
    expect(Notification.where(user: payment.order.user, type: "payment_expired").count).to eq(1)
  end

  it "uses separate identities for distinct events and repeated payment rejections" do
    _user, order, payment = order_case(payment_status: "rejected")
    admin = User.create!(name: "Rejector", email: "rejector-#{SecureRandom.hex(4)}@example.com", password: "password123", role: "admin")
    first_event = PaymentVerificationEvent.create!(payment:, admin:, decision: "rejected")
    first = create_event(event_type: "payment_rejected", source: first_event)
    second_event = PaymentVerificationEvent.create!(payment:, admin:, decision: "rejected")
    second = create_event(event_type: "payment_rejected", source: second_event)
    other_type = create_event(event_type: "order_created", source: order)

    expect(second.id).not_to eq(first.id)
    expect(other_type.id).not_to eq(first.id)
    expect(Notification.where(user: order.user).count).to eq(3)
  end

  it "treats only the configured unique key as a replay and propagates database errors" do
    user, order, = order_case
    first = create_event(event_type: "order_created", source: order)
    original_insert = Notification.method(:insert_all)
    original_find = Notification.method(:find_by)
    first_lookup = true
    allow(Notification).to receive(:find_by) do |*args, **kwargs|
      if first_lookup
        first_lookup = false
        nil
      else
        original_find.call(*args, **kwargs)
      end
    end
    allow(Notification).to receive(:insert_all) do |rows, **options|
      original_insert.call(rows, **options)
    end

    replay = create_event(event_type: "order_created", source: order)
    expect(replay.id).to eq(first.id)
    expect(Notification.where(user:).count).to eq(1)

    allow(Notification).to receive(:insert_all).and_raise(ActiveRecord::StatementInvalid, "database is locked")
    order.update!(status: "completed", completed_at: Time.current)
    expect do
      create_event(event_type: "order_completed", source: order)
    end.to raise_error(ActiveRecord::StatementInvalid, "database is locked")
  end

  it "rolls back the notification when a later operation in its transaction fails" do
    user, order, = order_case

    expect do
      ActiveRecord::Base.transaction do
        described_class.call!(event_type: "order_created", source: order)
        raise ActiveRecord::Rollback
      end
    end.not_to change { Notification.where(user:).count }
  end

  uses_transaction "serializes identical event creation across separate SQLite connections"
  it "serializes identical event creation across separate SQLite connections" do
    _user, order, = order_case
    @concurrency_order = order
    writer_ready = Queue.new
    release_writer = Queue.new
    contender_blocked = Queue.new
    release_busy_handler = Queue.new
    results = Queue.new
    identities = Queue.new
    writer = Thread.new do
      ActiveRecord::Base.connection_pool.with_connection do |connection|
        identities << [ :writer, connection.object_id, connection.raw_connection.object_id ]
        ActiveRecord::Base.transaction do
          results << [ :writer, described_class.call!(event_type: "order_created", source: Order.find(order.id)).id ]
          writer_ready << true
          release_writer.pop
        end
      end
    rescue StandardError => error
      results << [ :writer_error, error ]
    end

    contender = nil
    begin
      Timeout.timeout(10) { writer_ready.pop }
      contender = Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do |connection|
          identities << [ :contender, connection.object_id, connection.raw_connection.object_id ]
          raw = connection.raw_connection
          signaled = false
          raw.busy_handler do |_attempt|
            unless signaled
              contender_blocked << true
              signaled = true
              release_busy_handler.pop
            end
            true
          end
          begin
            ActiveRecord::Base.transaction do
              results << [ :contender, described_class.call!(event_type: "order_created", source: Order.find(order.id)).id ]
            end
          ensure
            raw.busy_timeout = 5_000
          end
        end
      rescue StandardError => error
        results << [ :contender_error, error ]
      end

      Timeout.timeout(10) { contender_blocked.pop }
      release_writer << true
      writer.join(10)
      expect(writer).not_to be_alive
      release_busy_handler << :resume
      contender.join(10)
      expect(contender).not_to be_alive
      connection_ids = 2.times.to_h do
        role, adapter_id, raw_id = Timeout.timeout(10) { identities.pop }
        [ role, [ adapter_id, raw_id ] ]
      end
      expect(connection_ids.fetch(:writer)).not_to eq(connection_ids.fetch(:contender))
      outcomes = 2.times.map { Timeout.timeout(10) { results.pop } }
      errors = outcomes.select { |entry| entry.first.to_s.end_with?("error") }
      raise errors.first.last if errors.any?
      expect(outcomes.map(&:last).uniq.length).to eq(1)
      expect(Notification.where(user: order.user, type: "order_created").count).to eq(1)
    ensure
      release_writer << true if writer&.alive?
      release_busy_handler << :resume if contender&.alive?
      writer&.join
      contender&.join
    end
  end
end
