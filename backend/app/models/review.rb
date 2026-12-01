class Review < ApplicationRecord
  belongs_to :user
  belongs_to :product
  belongs_to :order_item
  validates :user, :product, :order_item, :rating, presence: true
  validates :rating, numericality: { only_integer: true, greater_than_or_equal_to: 1, less_than_or_equal_to: 5 }
  validates :comment, length: { maximum: 2_000 }, allow_nil: true
  validate :purchase_relationships_match

  private

  def purchase_relationships_match
    return if order_item.blank?
    return if order_item.order.blank?

    errors.add(:user, "harus merupakan pemilik pesanan item") if user_id.present? && order_item.order.user_id != user_id
    errors.add(:product, "harus merupakan produk pada item pesanan") if product_id.present? && order_item.product_id != product_id
  end
end
