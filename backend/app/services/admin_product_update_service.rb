class AdminProductUpdateService
  class StockConflict < StandardError; end
  class InvalidStockRequest < StandardError
    attr_reader :details

    def initialize(message, details = {})
      @details = details
      super(message)
    end
  end

  def self.call(product:, attributes:, admin:)
    new(product:, attributes:, admin:).call
  end

  def initialize(product:, attributes:, admin:)
    @product = product
    @attributes = attributes
    @admin = admin
  end

  def call
    Product.transaction do
      @product.reload
      previous_stock = @product.stock_on_hand
      stock_requested = @attributes.key?(:stock_on_hand)
      requested_stock = @attributes.delete(:stock_on_hand)
      expected_stock = @attributes.delete(:expected_stock_on_hand)
      stock_change_reason = @attributes.delete(:stock_change_reason)

      if stock_requested
        requested_stock = parse_stock_integer(requested_stock, "stock_on_hand")
        expected_stock = parse_stock_integer(expected_stock, "expected_stock_on_hand")
        raise StockConflict unless expected_stock == previous_stock
      end

      @product.assign_attributes(@attributes)
      @product.stock_on_hand = requested_stock if stock_requested
      raise ActiveRecord::RecordInvalid, @product unless @product.valid?
      requested_stock = @product.stock_on_hand if stock_requested

      if stock_requested && requested_stock != previous_stock
        reason = normalize_reason(stock_change_reason)
        update_stock!(previous_stock, requested_stock)
        @product.reload
        @product.assign_attributes(@attributes)
        @product.save!
        create_movement(previous_stock, requested_stock, reason)
      else
        @product.save!
      end
      @product
    end
  end

  private

  def update_stock!(previous_stock, requested_stock)
    updated = Product.where(id: @product.id, stock_on_hand: previous_stock)
                     .where("reserved_stock <= ?", requested_stock)
                     .update_all([ "stock_on_hand = ?, updated_at = ?", requested_stock, Time.current ])
    raise StockConflict unless updated == 1
  rescue ActiveRecord::StatementInvalid => error
    raise unless error.cause.is_a?(SQLite3::BusyException)

    raise StockConflict
  end

  def create_movement(previous_stock, requested_stock, reason)
    delta = requested_stock - previous_stock
    InventoryMovement.create!(
      product: @product,
      movement_type: delta.positive? ? "stock_in" : "stock_out",
      quantity: delta,
      stock_before: previous_stock,
      stock_after: requested_stock,
      notes: reason,
      created_by: @admin
    )
  end

  def parse_stock_integer(value, name)
    parsed = if value.is_a?(Integer)
      value
    elsif value.is_a?(String) && value.match?(/\A\d+\z/)
      value.to_i
    end

    return parsed if parsed && parsed >= 0

    raise InvalidStockRequest.new("#{name} harus berupa bilangan bulat non-negatif.", { name => "tidak valid" })
  end

  def normalize_reason(value)
    reason = value.is_a?(String) ? value.strip : ""
    return reason if reason.present?

    raise InvalidStockRequest.new("Alasan perubahan stok wajib diisi.", { stock_change_reason: "wajib diisi saat stok berubah" })
  end
end
