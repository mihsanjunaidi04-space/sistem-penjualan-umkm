export type ReportGroupBy = 'day' | 'month'
export type CsvReport = 'sales' | 'orders' | 'products'

export interface ApiEnvelope<T> {
  success: boolean
  data: T
  message: string
}

export interface ReportPeriod {
  from: string
  to: string
  timezone: 'Asia/Makassar' | string
}

export interface ComparedValue {
  current: number
  previous: number
  delta: number
  percentage_delta: number | null
}

export interface AnalyticsMetricSet {
  sales: {
    orders_count: ComparedValue
    products_quantity: ComparedValue
    product_gross_amount: ComparedValue
    verified_payment_amount: ComparedValue
    processed_refund_amount: ComparedValue
    net_receipts_amount: ComparedValue
  }
  orders: {
    total_orders: ComparedValue
    by_status: Record<string, ComparedValue>
  }
  products: {
    total_quantity: ComparedValue
    gross_product_amount: ComparedValue
    processed_refund_amount: ComparedValue
    total_products_sold: ComparedValue
  }
}

export interface SalesSeriesRow {
  bucket: string
  orders_count: number
  products_quantity: number
  product_gross_amount: number
  verified_payment_amount: number
  processed_refund_amount: number
  net_receipts_amount: number
}

export interface OrdersSeriesRow {
  period: string
  total_orders: number
  by_status: Record<string, number>
}

export interface AnalyticsReport {
  periods: {
    current: ReportPeriod
    previous: ReportPeriod
  }
  group_by: ReportGroupBy
  metrics: AnalyticsMetricSet
  series: {
    sales: {
      current: SalesSeriesRow[]
      previous: SalesSeriesRow[]
    }
    orders: {
      current: OrdersSeriesRow[]
      previous: OrdersSeriesRow[]
    }
  }
}

export interface DashboardSummary {
  period: ReportPeriod
  summary: {
    orders_created: number
    verified_payments: { count: number; amount: number }
    processed_refunds: { count: number; amount: number }
    net_receipts: number
    products_sold: { quantity: number; gross_subtotal: number }
    inventory: {
      stock_on_hand: number
      reserved_stock: number
      available_stock: number
    }
  }
}

export interface ReportFilters {
  from: string
  to: string
}

export interface AnalyticsFilters extends ReportFilters {
  group_by: ReportGroupBy
}
