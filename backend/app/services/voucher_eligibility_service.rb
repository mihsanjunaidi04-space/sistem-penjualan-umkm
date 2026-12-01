class VoucherEligibilityService
  Result = Struct.new(:valid, :voucher, :discount_amount, :code, :message, keyword_init: true) do
    def valid?
      valid
    end
  end

  MESSAGES = {
    "VOUCHER_INVALID" => "Kode voucher tidak valid.",
    "VOUCHER_INACTIVE" => "Voucher tidak aktif.",
    "VOUCHER_NOT_STARTED" => "Voucher belum dapat digunakan.",
    "VOUCHER_EXPIRED" => "Voucher sudah tidak berlaku.",
    "VOUCHER_MINIMUM_NOT_MET" => "Minimum pembelian voucher belum terpenuhi.",
    "VOUCHER_USAGE_LIMIT_REACHED" => "Voucher sudah tidak dapat digunakan.",
    "VOUCHER_USER_LIMIT_REACHED" => "Voucher sudah tidak dapat digunakan."
  }.freeze

  def self.call(voucher:, user:, subtotal:, now: Time.current)
    new(voucher:, user:, subtotal:, now:).call
  end

  def initialize(voucher:, user:, subtotal:, now:)
    @voucher = voucher
    @user = user
    @subtotal = subtotal
    @now = now
  end

  def call
    return failure("VOUCHER_INVALID") unless @voucher
    return failure("VOUCHER_INACTIVE") unless @voucher.is_active?
    return failure("VOUCHER_NOT_STARTED") if @voucher.starts_at && @now < @voucher.starts_at
    return failure("VOUCHER_EXPIRED") if @voucher.expires_at && @now >= @voucher.expires_at
    return failure("VOUCHER_MINIMUM_NOT_MET") if @subtotal < @voucher.minimum_purchase
    return failure("VOUCHER_USAGE_LIMIT_REACHED") if global_limit_reached?
    return failure("VOUCHER_USER_LIMIT_REACHED") if user_limit_reached?

    Result.new(valid: true, voucher: @voucher, discount_amount: discount_amount, message: "Voucher dapat digunakan.")
  end

  private

  def reserved_or_used_redemptions
    @voucher.voucher_redemptions.where(status: %w[reserved used])
  end

  def global_limit_reached?
    @voucher.usage_limit.positive? && reserved_or_used_redemptions.count >= @voucher.usage_limit
  end

  def user_limit_reached?
    @voucher.per_user_limit.positive? && reserved_or_used_redemptions.where(user_id: @user.id).count >= @voucher.per_user_limit
  end

  def discount_amount
    if @voucher.discount_type == "fixed"
      [ @voucher.discount_value, @subtotal ].min
    else
      calculated = (@subtotal * @voucher.discount_value) / 100
      @voucher.maximum_discount.positive? ? [ calculated, @voucher.maximum_discount ].min : calculated
    end
  end

  def failure(code)
    Result.new(valid: false, code:, message: MESSAGES.fetch(code))
  end
end
