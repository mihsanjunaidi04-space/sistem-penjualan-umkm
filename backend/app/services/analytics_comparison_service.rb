require "bigdecimal"

class AnalyticsComparisonService
  GROUPS = SalesReportService::GROUPS

  class Error < StandardError
    attr_reader :code, :details

    def initialize(code, message, details = {})
      @code = code
      @details = details
      super(message)
    end
  end

  def self.call(from:, to:, group_by: "day")
    new(from:, to:, group_by:).call
  end

  def initialize(from:, to:, group_by:)
    @current_period = ReportingPeriod.new(from:, to:)
    unless GROUPS.include?(group_by)
      raise Error.new("REPORT_GROUP_BY_INVALID", "group_by harus bernilai day atau month.")
    end

    @group_by = group_by
    period_days = (@current_period.to_date - @current_period.from_date).to_i + 1
    previous_to = @current_period.from_date - 1
    previous_from = previous_to - (period_days - 1)
    @previous_period = ReportingPeriod.new(from: previous_from.iso8601, to: previous_to.iso8601)
  end

  def call
    current = reports_for(@current_period)
    previous = reports_for(@previous_period)

    {
      periods: {
        current: period_payload(@current_period),
        previous: period_payload(@previous_period)
      },
      group_by: @group_by,
      metrics: {
        sales: compare_hash(current[:sales][:totals], previous[:sales][:totals]),
        orders: compare_orders(current[:orders][:totals], previous[:orders][:totals]),
        products: compare_hash(current[:products][:totals], previous[:products][:totals])
      },
      series: {
        sales: {
          current: current[:sales][:series],
          previous: previous[:sales][:series]
        },
        orders: {
          current: current[:orders][:series],
          previous: previous[:orders][:series]
        }
      }
    }
  end

  private

  def reports_for(period)
    {
      sales: SalesReportService.call(period:, group_by: @group_by),
      orders: OrderReportService.call(period:, group_by: @group_by),
      products: ProductReportService.call(period:, page: 1, per_page: 1)
    }
  end

  def compare_orders(current, previous)
    {
      total_orders: comparison(current.fetch(:total_orders), previous.fetch(:total_orders)),
      by_status: current.fetch(:by_status).keys.index_with do |status|
        comparison(current.fetch(:by_status).fetch(status), previous.fetch(:by_status).fetch(status, 0))
      end
    }
  end

  def compare_hash(current, previous)
    current.each_with_object({}) do |(key, value), result|
      result[key] = comparison(value, previous.fetch(key, 0))
    end
  end

  def comparison(current, previous)
    delta = current - previous
    percentage_delta = if previous.positive?
      ((BigDecimal(delta.to_s) * 100) / BigDecimal(previous.to_s)).round(6).to_f
    end

    {
      current: current,
      previous: previous,
      delta: delta,
      percentage_delta: percentage_delta
    }
  end

  def period_payload(period)
    {
      from: period.from_date.iso8601,
      to: period.to_date.iso8601,
      timezone: ReportingPeriod::TIME_ZONE
    }
  end
end
