class InventoryReservationExpiryService
  def self.call(now: Time.current)
    order_ids = InventoryReservation.where(status: "reserved").where("expires_at <= ?", now).distinct.pluck(:order_id)
    order_ids.each { |order_id| release(order_id, now) }
  end

  def self.release(order_id, now)
    ActiveRecord::Base.transaction do
      order = Order.lock.find(order_id)
      next unless order.status == "awaiting_payment"
      reservations = order.inventory_reservations.where(status: "reserved").where("expires_at <= ?", now)
      next unless reservations.exists?

      payment = Payment.lock.find_by(order_id: order.id)
      next if payment && !%w[pending rejected waiting_verification expired].include?(payment.status)
      if payment&.payment_proofs&.where(status: "submitted")&.where("uploaded_at <= ?", order.payment_deadline_at)&.exists?
        next
      end

      InventoryReservationReleaseService.call!(order: order, reason: "Reservasi kedaluwarsa", now: now)
      payment&.update!(status: "expired")
      order.update!(status: "cancelled", cancelled_at: now)
      NotificationEventService.call!(event_type: "payment_expired", source: payment) if payment
    end
  rescue InventoryReservationReleaseService::Error => error
    Rails.logger.error({ event: "reservation.expiry_failed", order_id: order_id, error: error.code }.to_json)
    nil
  end
end
