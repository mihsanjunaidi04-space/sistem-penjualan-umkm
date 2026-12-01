class Voucher < ApplicationRecord
  has_many :voucher_redemptions, dependent: :restrict_with_error

  before_destroy :prevent_physical_deletion

  before_validation :normalize_code

  validates :code, presence: true, length: { maximum: 80 }, uniqueness: { case_sensitive: false }
  validates :discount_type, presence: true, inclusion: { in: %w[fixed percentage] }
  validates :discount_value, numericality: { only_integer: true, greater_than: 0 }
  validates :minimum_purchase, :maximum_discount, :usage_limit, :per_user_limit,
            numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :discount_value, numericality: { only_integer: true, less_than_or_equal_to: 100 },
            if: -> { discount_type == "percentage" }

  def self.normalize_code(value)
    value.to_s.strip.upcase.presence
  end

  private

  def normalize_code
    self.code = self.class.normalize_code(code)
  end

  def prevent_physical_deletion
    errors.add(:base, "Voucher tidak dapat dihapus secara fisik. Nonaktifkan voucher.")
    throw(:abort)
  end
end
