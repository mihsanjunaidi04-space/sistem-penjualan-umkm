class NotificationEventService
  DEDUPE_INDEX = "index_notifications_on_user_id_and_event_key"
  VERSION = "v1"

  class InvalidTransition < StandardError; end
  class DedupeConflictInconsistent < StandardError; end

  EVENT_COPY = {
    "order_created" => [ "Pesanan dibuat", ->(order) { "Pesanan #{order.order_number} berhasil dibuat." } ],
    "payment_approved" => [ "Pembayaran disetujui", ->(order) { "Pembayaran untuk pesanan #{order.order_number} telah disetujui." } ],
    "payment_rejected" => [ "Bukti pembayaran ditolak", ->(order) { "Bukti pembayaran untuk pesanan #{order.order_number} ditolak. Anda dapat mengunggah ulang sebelum batas pembayaran awal." } ],
    "payment_expired" => [ "Pembayaran kedaluwarsa", ->(order) { "Batas pembayaran untuk pesanan #{order.order_number} telah berakhir dan pesanan dibatalkan." } ],
    "order_cancelled" => [ "Pesanan dibatalkan", ->(order) { "Pesanan #{order.order_number} telah dibatalkan." } ],
    "order_shipped" => [ "Pesanan dikirim", ->(order) { "Pesanan #{order.order_number} telah dikirim." } ],
    "order_completed" => [ "Pesanan selesai", ->(order) { "Pesanan #{order.order_number} telah selesai." } ]
  }.freeze

  def self.call!(event_type:, source:)
    new(event_type:, source:).call!
  end

  def initialize(event_type:, source:)
    @event_type = event_type.to_s
    @source = source
  end

  def call!
    raise InvalidTransition, "Notification events must be created inside the business transaction" unless ActiveRecord::Base.connection.transaction_open?
    raise InvalidTransition, "Unsupported notification event type" unless Notification::TYPES.include?(@event_type)

    order, source_type, source_id = resolve_transition!
    user = order.user
    raise InvalidTransition, "Notification recipient must be the customer who owns the order" unless user.customer?
    event_key = [ VERSION, @event_type, "order", order.id, "source", source_type, source_id ].join(":")
    title, message_builder = EVENT_COPY.fetch(@event_type)
    attributes = {
      user_id: user.id,
      type: @event_type,
      title: title,
      message: message_builder.call(order),
      data: { order_id: order.id }.to_json,
      event_key: event_key,
      created_at: Time.current,
      updated_at: Time.current
    }

    existing = Notification.find_by(user_id: user.id, event_key: event_key)
    return verify_existing!(existing, attributes) if existing

    candidate = Notification.new(attributes)
    raise ActiveRecord::RecordInvalid, candidate unless candidate.valid?

    result = Notification.insert_all([ attributes ], unique_by: DEDUPE_INDEX, returning: %w[id])
    return Notification.find(result.rows.first.first) if result.rows.any?

    existing = Notification.find_by(user_id: user.id, event_key: event_key)
    raise DedupeConflictInconsistent, "Notification dedupe conflict did not resolve to the expected user/event key" unless existing

    verify_existing!(existing, attributes)
  end

  private

  def resolve_transition!
    case @event_type
    when "order_created"
      ensure_source!(Order)
      raise InvalidTransition, "Order must be persisted" unless @source.persisted?
      [ @source, "order", @source.id ]
    when "payment_approved", "payment_rejected"
      ensure_source!(PaymentVerificationEvent)
      expected_decision = @event_type == "payment_approved" ? "approved" : "rejected"
      raise InvalidTransition, "Payment verification decision does not match notification type" unless @source.decision == expected_decision

      payment = @source.payment
      order = payment.order
      expected_status = @event_type == "payment_approved" ? "paid" : "rejected"
      raise InvalidTransition, "Payment is not in the state for this notification" unless payment.status == expected_status

      [ order, "payment_verification_event", @source.id ]
    when "payment_expired"
      ensure_source!(Payment)
      raise InvalidTransition, "Payment must be expired" unless @source.status == "expired"
      [ @source.order, "payment", @source.id ]
    when "order_cancelled"
      ensure_source!(CancellationRequest)
      raise InvalidTransition, "Cancellation must be approved" unless @source.status == "approved"
      [ @source.order, "cancellation_request", @source.id ]
    when "order_shipped"
      ensure_source!(Shipment)
      order = Order.find(@source.order_id)
      raise InvalidTransition, "Shipment and order must be shipped" unless @source.status == "shipped" && order.status == "shipped"
      [ order, "shipment", @source.id ]
    when "order_completed"
      ensure_source!(Order)
      raise InvalidTransition, "Order must be completed" unless @source.persisted? && @source.status == "completed"
      [ @source, "order", @source.id ]
    end
  end

  def ensure_source!(expected_class)
    raise InvalidTransition, "Invalid source for #{@event_type}" unless @source.is_a?(expected_class) && @source.persisted?
  end

  def verify_existing!(existing, attributes)
    expected = attributes.slice(:type, :title, :message, :data)
    actual = existing.attributes.symbolize_keys.slice(*expected.keys)
    raise DedupeConflictInconsistent, "Existing notification does not match the event identity" unless actual == expected

    existing
  end
end
