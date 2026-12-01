class ReviewService
  class Error < StandardError
    attr_reader :code, :status

    def initialize(code, message, status: :unprocessable_content)
      @code = code
      @status = status
      super(message)
    end
  end

  def self.eligible_order_items(user:)
    OrderItem.joins(order: :payment)
             .left_outer_joins(:review)
             .where(orders: { user_id: user.id, status: "completed" })
             .where(payments: { status: "paid" })
             .where.not(payments: { verified_at: nil })
             .where(reviews: { id: nil })
             .includes(:order, :product)
             .order("orders.completed_at DESC, order_items.id DESC")
  end

  def self.create!(user:, order_item_id:, rating:, comment:)
    ActiveRecord::Base.transaction do
      order_item = owned_order_items(user).includes(:order, :product).find_by(id: order_item_id)
      raise Error.new("ORDER_ITEM_NOT_FOUND", "Item pesanan tidak ditemukan.", status: :not_found) unless order_item
      raise Error.new("REVIEW_NOT_ELIGIBLE", "Item pesanan belum memenuhi syarat untuk diulas.") unless eligible?(order_item)
      raise Error.new("REVIEW_ALREADY_EXISTS", "Ulasan untuk item pesanan ini sudah tersedia.", status: :conflict) if Review.exists?(order_item_id: order_item.id)

      ReviewRateLimiter.consume!(user_id: user.id)
      Review.create!(user:, product: order_item.product, order_item:, rating:, comment:, is_visible: true)
    end
  rescue ActiveRecord::RecordNotUnique
    raise Error.new("REVIEW_ALREADY_EXISTS", "Ulasan untuk item pesanan ini sudah tersedia.", status: :conflict)
  end

  def self.update!(user:, review_id:, rating:, comment:)
    ActiveRecord::Base.transaction do
      review = user.reviews.where(is_visible: true).find_by(id: review_id)
      raise Error.new("REVIEW_NOT_FOUND", "Ulasan tidak ditemukan.", status: :not_found) unless review

      review.update!(rating:, comment:)
      review
    end
  end

  def self.moderate!(review_id:, admin:, is_visible:, reason:, request:)
    ActiveRecord::Base.transaction do
      review = Review.find(review_id)
      previous_visibility = review.is_visible
      review.update!(is_visible:)
      action = is_visible ? "review_unhidden" : "review_hidden"
      AuditLog.create!(
        user: admin,
        action:,
        resource_type: "Review",
        resource_id: review.id.to_s,
        ip_address: request.remote_ip,
        user_agent: request.user_agent,
        metadata: { reason:, previous_is_visible: previous_visibility, is_visible: }.to_json
      )
      review
    end
  rescue ActiveRecord::RecordNotFound
    raise Error.new("REVIEW_NOT_FOUND", "Ulasan tidak ditemukan.", status: :not_found)
  end

  def self.eligible?(order_item)
    order = order_item.order
    payment = order.payment
    order.status == "completed" && payment&.status == "paid" && payment.verified_at.present?
  end
  private_class_method :eligible?

  def self.owned_order_items(user)
    OrderItem.joins(:order).where(orders: { user_id: user.id })
  end
  private_class_method :owned_order_items
end
