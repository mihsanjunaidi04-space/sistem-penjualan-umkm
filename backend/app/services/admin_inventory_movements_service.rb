class AdminInventoryMovementsService
  DEFAULT_PAGE = 1
  DEFAULT_PER_PAGE = 20
  MAX_PER_PAGE = 100

  class Error < StandardError
    attr_reader :code, :details

    def initialize(code, message, details = {})
      @code = code
      @details = details
      super(message)
    end
  end

  def self.call(page: nil, per_page: nil, product_id: nil, movement_type: nil, from: nil, to: nil)
    new(page:, per_page:, product_id:, movement_type:, from:, to:).call
  end

  def initialize(page:, per_page:, product_id:, movement_type:, from:, to:)
    @page = parse_integer(page, "page", DEFAULT_PAGE, minimum: 1)
    @per_page = parse_integer(per_page, "per_page", DEFAULT_PER_PAGE, minimum: 1, maximum: MAX_PER_PAGE)
    @product_id = parse_filter_integer(product_id, "product_id")
    @movement_type = parse_movement_type(movement_type)
    @period = ReportingPeriod.new(from:, to:) if from.present? || to.present?
  end

  def call
    movements = InventoryMovement.includes(:product, :created_by)
    movements = movements.where(product_id: @product_id) if @product_id
    movements = movements.where(movement_type: @movement_type) if @movement_type
    movements = movements.where(created_at: @period.start_at...@period.end_at) if @period

    total_count = movements.count
    records = movements.order(created_at: :desc, id: :desc)
      .offset((@page - 1) * @per_page)
      .limit(@per_page)

    {
      movements: records.map { |movement| serialize(movement) },
      pagination: {
        page: @page,
        per_page: @per_page,
        total_count: total_count,
        total_pages: (total_count + @per_page - 1) / @per_page
      }
    }
  end

  private

  def serialize(movement)
    {
      id: movement.id,
      product: { id: movement.product.id, name: movement.product.name, sku: movement.product.sku },
      movement_type: movement.movement_type,
      quantity: movement.quantity,
      stock_before: movement.stock_before,
      stock_after: movement.stock_after,
      notes: movement.notes,
      reference: movement.reference,
      created_by: movement.created_by && { id: movement.created_by.id, name: movement.created_by.name },
      created_at: movement.created_at.iso8601
    }
  end

  def parse_filter_integer(value, name)
    return if value.blank?

    parsed = if value.is_a?(Integer)
      value
    elsif value.is_a?(String) && value.match?(/\A\d+\z/)
      value.to_i
    end
    return parsed if parsed && parsed.positive? && Product.exists?(id: parsed)

    raise Error.new("INVENTORY_MOVEMENT_FILTER_INVALID", "Filter #{name} tidak valid.", { name => "tidak valid" })
  end

  def parse_movement_type(value)
    return if value.blank?
    return value if InventoryMovement::MOVEMENT_TYPES.include?(value)

    raise Error.new("INVENTORY_MOVEMENT_FILTER_INVALID", "Filter movement_type tidak valid.", { movement_type: "tidak valid" })
  end

  def parse_integer(value, name, default, minimum:, maximum: nil)
    return default if value.nil?

    parsed = if value.is_a?(Integer)
      value
    elsif value.is_a?(String) && value.match?(/\A\d+\z/)
      value.to_i
    end
    return parsed if parsed && parsed >= minimum && (!maximum || parsed <= maximum)

    constraint = maximum ? "#{minimum} sampai #{maximum}" : "minimal #{minimum}"
    raise Error.new("REPORT_PAGINATION_INVALID", "Parameter #{name} harus berupa bilangan bulat #{constraint}.", { name => "tidak valid" })
  end
end
