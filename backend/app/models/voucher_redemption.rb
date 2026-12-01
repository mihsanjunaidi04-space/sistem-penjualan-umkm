class VoucherRedemption < ApplicationRecord
  belongs_to :voucher
  belongs_to :user
  belongs_to :order
  validates :voucher, :user, presence: true
  validates :status, inclusion: { in: %w[reserved used released] }
  validate :user_must_own_order

  private

  def user_must_own_order
    return unless order && user
    return if order.user_id == user_id

    errors.add(:user, "harus sama dengan pemilik order")
  end
end
