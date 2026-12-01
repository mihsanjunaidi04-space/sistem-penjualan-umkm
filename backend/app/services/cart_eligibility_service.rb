class CartEligibilityService
  Result = Struct.new(:eligible, :subtotal, :code, :message, keyword_init: true) do
    def eligible?
      eligible
    end
  end

  def self.call(cart_items:)
    subtotal = 0

    cart_items.includes(product: :category).order(:product_id).each do |item|
      product = item.product
      quantity = item.quantity.to_i

      unless product.is_active? && product.category.is_active?
        return failure("PRODUCT_UNAVAILABLE", "Produk #{product.name} tidak tersedia.")
      end

      return failure("INVALID_QUANTITY", "Kuantitas produk tidak valid.") unless quantity.positive?

      available_stock = product.stock_on_hand - product.reserved_stock
      if quantity > available_stock
        return failure("STOCK_UNAVAILABLE", "Stok produk #{product.name} tidak mencukupi.")
      end

      subtotal += product.price * quantity
    end

    Result.new(eligible: true, subtotal:)
  end

  def self.failure(code, message)
    Result.new(eligible: false, code:, message:)
  end
  private_class_method :failure
end
