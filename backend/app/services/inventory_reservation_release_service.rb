class InventoryReservationReleaseService
  class Error < StandardError
    attr_reader :code

    def initialize(code, message)
      @code = code
      super(message)
    end
  end

  def self.call!(order:, reason:, actor: nil, now: Time.current)
    ActiveRecord::Base.transaction do
      reservations = order.inventory_reservations.where(status: "reserved").order(:product_id).to_a

      reservations.each do |reservation|
        product = Product.lock.find(reservation.product_id)
        raise Error.new("RESERVATION_INVALID", "Reservasi stok tidak konsisten.") if product.reserved_stock < reservation.quantity

        before = product.stock_on_hand - product.reserved_stock
        updated = Product.where(id: product.id).where("reserved_stock >= ?", reservation.quantity)
          .update_all([ "reserved_stock = reserved_stock - ?, updated_at = ?", reservation.quantity, now ])
        raise Error.new("RESERVATION_INVALID", "Reservasi stok tidak dapat dilepas.") unless updated == 1

        product.reload
        reservation.update!(status: "released", released_at: now)
        InventoryMovement.create!(
          product: product,
          order: order,
          movement_type: "reservation_release",
          quantity: reservation.quantity,
          stock_before: before,
          stock_after: product.stock_on_hand - product.reserved_stock,
          reference: order.order_number,
          notes: reason,
          created_by: actor
        )
      end

      redemptions = VoucherRedemption.where(order_id: order.id, status: "reserved")
      raise Error.new("VOUCHER_REDEMPTION_INVALID", "Pemilik reservasi voucher tidak konsisten.") if redemptions.where.not(user_id: order.user_id).exists?

      redemptions.update_all(status: "released", released_at: now, updated_at: now)
    end
  end
end
