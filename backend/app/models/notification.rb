class Notification < ApplicationRecord
  self.inheritance_column = :_type_disabled

  TYPES = %w[
    order_created
    payment_approved
    payment_rejected
    payment_expired
    order_cancelled
    order_shipped
    order_completed
  ].freeze

  belongs_to :user

  validates :user, :type, :title, :message, :event_key, presence: true
  validates :type, inclusion: { in: TYPES }
  validates :event_key, length: { maximum: 180 }
end
