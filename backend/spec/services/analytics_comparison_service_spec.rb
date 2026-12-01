require "rails_helper"

RSpec.describe AnalyticsComparisonService do
  ANALYTICS_STATUSES = OrderReportService::ORDER_STATUSES
  SALES_KEYS = SalesReportService::METRIC_KEYS
  PRODUCT_KEYS = %i[total_quantity gross_product_amount processed_refund_amount total_products_sold].freeze

  def stub_reports(sales_results: nil, order_results: nil, product_results: nil)
    sales_results ||= [ sales_totals(0), sales_totals(0) ]
    order_results ||= [ order_totals(0), order_totals(0) ]
    product_results ||= [ product_totals(0), product_totals(0) ]
    allow(SalesReportService).to receive(:call).and_return(*sales_results)
    allow(OrderReportService).to receive(:call).and_return(*order_results)
    allow(ProductReportService).to receive(:call).and_return(*product_results)
  end

  def sales_totals(value)
    {
      period: {}, group_by: "day",
      totals: SALES_KEYS.index_with { value },
      series: [ { bucket: "bucket-#{value}" } ]
    }
  end

  def order_totals(value)
    {
      period: {}, group_by: "day",
      totals: { total_orders: value, by_status: ANALYTICS_STATUSES.index_with { value } },
      series: [ { period: "period-#{value}" } ]
    }
  end

  def product_totals(value)
    { totals: PRODUCT_KEYS.index_with { value }, products: [], pagination: {} }
  end

  it "builds equal-length immediately preceding WITA periods, including leap/year boundaries" do
    current_periods = []
    allow(SalesReportService).to receive(:call) do |period:, group_by:|
      current_periods << period
      sales_totals(0).merge(group_by: group_by)
    end
    allow(OrderReportService).to receive(:call) { order_totals(0) }
    allow(ProductReportService).to receive(:call) { product_totals(0) }

    result = described_class.call(from: "2024-03-01", to: "2024-03-31", group_by: "month")

    expect(result[:periods]).to eq(
      current: { from: "2024-03-01", to: "2024-03-31", timezone: "Asia/Makassar" },
      previous: { from: "2024-01-30", to: "2024-02-29", timezone: "Asia/Makassar" }
    )
    expect(current_periods.map { |period| [ period.start_at, period.end_at ] }).to eq([
      [ Time.utc(2024, 2, 29, 16), Time.utc(2024, 3, 31, 16) ],
      [ Time.utc(2024, 1, 29, 16), Time.utc(2024, 2, 29, 16) ]
    ])
    expect(current_periods.map { |period| (period.to_date - period.from_date).to_i + 1 }).to eq([ 31, 31 ])
    expect(result[:group_by]).to eq("month")
  end

  it "returns service totals with absolute and six-decimal percentage deltas while keeping series separate" do
    current_sales = sales_totals(0).merge(totals: {
      orders_count: 4,
      products_quantity: 4,
      product_gross_amount: 10,
      verified_payment_amount: 20,
      processed_refund_amount: 4,
      net_receipts_amount: 18
    }, series: [ { bucket: "current" } ])
    previous_sales = sales_totals(0).merge(totals: {
      orders_count: 3,
      products_quantity: 3,
      product_gross_amount: 0,
      verified_payment_amount: 15,
      processed_refund_amount: 12,
      net_receipts_amount: -2
    }, series: [ { bucket: "previous" } ])
    current_orders = order_totals(0).merge(totals: { total_orders: 3, by_status: ANALYTICS_STATUSES.index_with { 0 } }, series: [ { period: "current" } ])
    previous_orders = order_totals(0).merge(totals: { total_orders: 3, by_status: ANALYTICS_STATUSES.index_with { 0 } }, series: [ { period: "previous" } ])
    current_products = product_totals(0).merge(totals: { total_quantity: 4, gross_product_amount: 10, processed_refund_amount: 4, total_products_sold: 2 })
    previous_products = product_totals(0).merge(totals: { total_quantity: 3, gross_product_amount: 0, processed_refund_amount: 12, total_products_sold: 1 })
    stub_reports(
      sales_results: [ current_sales, previous_sales ],
      order_results: [ current_orders, previous_orders ],
      product_results: [ current_products, previous_products ]
    )

    result = described_class.call(from: "2026-03-01", to: "2026-03-01")

    expect(result.dig(:metrics, :sales, :orders_count)).to eq(current: 4, previous: 3, delta: 1, percentage_delta: 33.333333)
    expect(result.dig(:metrics, :sales, :product_gross_amount)).to eq(current: 10, previous: 0, delta: 10, percentage_delta: nil)
    expect(result.dig(:metrics, :sales, :processed_refund_amount)).to eq(current: 4, previous: 12, delta: -8, percentage_delta: -66.666667)
    expect(result.dig(:metrics, :sales, :net_receipts_amount)).to eq(current: 18, previous: -2, delta: 20, percentage_delta: nil)
    expect(result.dig(:metrics, :orders, :total_orders)).to eq(current: 3, previous: 3, delta: 0, percentage_delta: 0.0)
    expect(result.dig(:metrics, :products, :total_products_sold)).to eq(current: 2, previous: 1, delta: 1, percentage_delta: 100.0)
    expect(result.dig(:series, :sales)).to eq(current: [ { bucket: "current" } ], previous: [ { bucket: "previous" } ])
    expect(result.dig(:series, :orders)).to eq(current: [ { period: "current" } ], previous: [ { period: "previous" } ])
    expect(result.dig(:series, :sales, :current).first).not_to have_key(:delta)
  end

  it "allows 366 days and returns zero-filled service series when comparison precedes available activity" do
    period = ReportingPeriod.new(from: "2025-01-01", to: "2026-01-01")
    before_counts = [ Order.count, Payment.count, OrderItem.count, Refund.count, Product.count ]
    result = described_class.call(from: "2025-01-01", to: "2026-01-01", group_by: "day")

    expect(result.dig(:periods, :previous)).to eq(
      from: "2024-01-01", to: "2024-12-31", timezone: "Asia/Makassar"
    )
    expect(result.dig(:series, :sales, :current)).to all(include(orders_count: 0, net_receipts_amount: 0))
    expect(result.dig(:series, :sales, :current).length).to eq(366)
    expect(result.dig(:series, :sales, :previous).length).to eq(366)
    expect(result.dig(:metrics, :sales, :verified_payment_amount)).to eq(current: 0, previous: 0, delta: 0, percentage_delta: nil)
    expect([ Order.count, Payment.count, OrderItem.count, Refund.count, Product.count ]).to eq(before_counts)
    expect { described_class.call(from: "2025-01-01", to: "2026-01-02") }
      .to raise_error(ReportingPeriod::Error) { |error| expect(error.code).to eq("REPORT_PERIOD_TOO_LONG") }
    expect(period.start_at).to eq(Time.utc(2024, 12, 31, 16))
  end

  it "keeps monthly current and comparison buckets separate across a year boundary" do
    result = described_class.call(from: "2091-12-20", to: "2092-01-18", group_by: "month")

    expect(result.dig(:periods, :previous)).to eq(
      from: "2091-11-20", to: "2091-12-19", timezone: "Asia/Makassar"
    )
    expect(result.dig(:series, :sales, :current).map { |row| row[:bucket] }).to eq(%w[2091-12 2092-01])
    expect(result.dig(:series, :sales, :previous).map { |row| row[:bucket] }).to eq(%w[2091-11 2091-12])
    expect(result.dig(:series, :orders, :current).map { |row| row[:period] }).to eq(%w[2091-12 2092-01])
    expect(result.dig(:series, :orders, :previous).map { |row| row[:period] }).to eq(%w[2091-11 2091-12])
  end

  it "rejects unsupported grouping using the report API error code" do
    expect { described_class.call(from: "2026-03-01", to: "2026-03-01", group_by: "year") }
      .to raise_error(AnalyticsComparisonService::Error) { |error| expect(error.code).to eq("REPORT_GROUP_BY_INVALID") }
  end
end
