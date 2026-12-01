import { useEffect, useState } from 'react'
import type { FormEvent } from 'react'
import { Link } from 'react-router-dom'
import { ApiError } from '../services/api'
import { reportsService } from '../services/reportsService'
import { validateReportPeriod, witaToday } from '../utils/reportPeriod'
import type {
  AnalyticsFilters,
  AnalyticsReport,
  ComparedValue,
  CsvReport,
  OrdersSeriesRow,
  ReportGroupBy,
  SalesSeriesRow,
} from '../types/reports'

const moneyFormatter = new Intl.NumberFormat('id-ID', { maximumFractionDigits: 0 })
const numberFormatter = new Intl.NumberFormat('id-ID', { maximumFractionDigits: 0 })
const percentageFormatter = new Intl.NumberFormat('id-ID', { maximumFractionDigits: 6 })

const salesLabels: Record<keyof AnalyticsReport['metrics']['sales'], string> = {
  orders_count: 'Pesanan dibuat',
  products_quantity: 'Kuantitas produk terjual',
  product_gross_amount: 'Penjualan bruto produk',
  verified_payment_amount: 'Pembayaran terverifikasi',
  processed_refund_amount: 'Refund diproses',
  net_receipts_amount: 'Penerimaan bersih',
}

const productLabels: Record<keyof AnalyticsReport['metrics']['products'], string> = {
  total_quantity: 'Kuantitas terjual',
  gross_product_amount: 'Penjualan bruto produk',
  processed_refund_amount: 'Refund diproses',
  total_products_sold: 'Produk dengan penjualan',
}

const statusLabels: Record<string, string> = {
  awaiting_payment: 'Menunggu pembayaran',
  processing: 'Diproses',
  shipped: 'Dikirim',
  completed: 'Selesai',
  cancelled: 'Dibatalkan',
}

function errorMessage(reason: unknown): string {
  if (reason instanceof ApiError) {
    if (reason.status === 401) return 'Sesi berakhir. Silakan masuk kembali.'
    if (reason.status === 403) return 'Akses ditolak. Halaman ini hanya untuk admin.'
    return reason.message
  }
  return reason instanceof Error ? reason.message : 'Laporan gagal dimuat. Silakan coba lagi.'
}

function formatNumber(value: number, money: boolean): string {
  return money ? `Rp ${moneyFormatter.format(value)}` : numberFormatter.format(value)
}

function periodLabel(period: { from: string; to: string; timezone: string }): string {
  return `${period.from} – ${period.to} (${period.timezone})`
}

function allMetricsAreZero(report: AnalyticsReport): boolean {
  const groups = [
    Object.values(report.metrics.sales),
    [report.metrics.orders.total_orders, ...Object.values(report.metrics.orders.by_status)],
    Object.values(report.metrics.products),
  ]
  return groups.flat().every((metric) => metric.current === 0 && metric.previous === 0)
}

export function AdminReportsPage() {
  const today = witaToday()
  const [from, setFrom] = useState(today)
  const [to, setTo] = useState(today)
  const [groupBy, setGroupBy] = useState<ReportGroupBy>('day')
  const [filters, setFilters] = useState<AnalyticsFilters>({ from: today, to: today, group_by: 'day' })
  const [report, setReport] = useState<AnalyticsReport | null>(null)
  const [loading, setLoading] = useState(true)
  const [error, setError] = useState('')
  const [filterError, setFilterError] = useState('')
  const [retry, setRetry] = useState(0)
  const [exporting, setExporting] = useState<CsvReport | null>(null)
  const [exportError, setExportError] = useState('')
  const [exportMessage, setExportMessage] = useState('')

  useEffect(() => {
    let active = true
    setLoading(true)
    setError('')
    reportsService.analytics(filters)
      .then((response) => { if (active) setReport(response.data) })
      .catch((reason: unknown) => { if (active) { setReport(null); setError(errorMessage(reason)) } })
      .finally(() => { if (active) setLoading(false) })
    return () => { active = false }
  }, [filters, retry])

  const applyFilters = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault()
    const invalid = validateReportPeriod(from, to)
    setFilterError(invalid ?? '')
    if (invalid) return
    setLoading(true)
    setError('')
    setFilters({ from, to, group_by: groupBy })
  }

  const exportReport = async (kind: CsvReport) => {
    setExporting(kind)
    setExportError('')
    setExportMessage('')
    try {
      const result = await reportsService.exportCsv(kind, filters, kind === 'products' ? undefined : filters.group_by)
      const objectUrl = URL.createObjectURL(result.blob)
      const link = document.createElement('a')
      link.href = objectUrl
      link.download = result.filename
      document.body.appendChild(link)
      link.click()
      link.remove()
      window.setTimeout(() => URL.revokeObjectURL(objectUrl), 0)
      setExportMessage(`File ${result.filename} berhasil disiapkan.`)
    } catch (reason: unknown) {
      setExportError(errorMessage(reason))
    } finally {
      setExporting(null)
    }
  }

  return <section className="reports-page">
    <div className="section-heading">
      <div><p className="eyebrow">Analitik admin</p><h2>Laporan dan perbandingan</h2><p>Definisi metrik mengikuti laporan backend. Periode menggunakan kalender WITA.</p></div>
      <Link className="button-secondary" to="/admin">Kembali ke dashboard</Link>
    </div>

    <form className="report-filters panel-card" onSubmit={applyFilters} noValidate>
      <label>Dari tanggal (WITA)<input type="date" value={from} onChange={(event) => setFrom(event.target.value)} /></label>
      <label>Sampai tanggal (WITA)<input type="date" value={to} onChange={(event) => setTo(event.target.value)} /></label>
      <label>Pengelompokan<select value={groupBy} onChange={(event) => setGroupBy(event.target.value as ReportGroupBy)}><option value="day">Harian</option><option value="month">Bulanan</option></select></label>
      <button type="submit" disabled={loading}>Terapkan filter</button>
      {filterError ? <p className="form-error report-filter-error" role="alert">{filterError}</p> : null}
    </form>

    <section className="panel-card report-export" aria-labelledby="report-export-title">
      <div><p className="eyebrow">Ekspor dasar</p><h3 id="report-export-title">Unduh CSV</h3><p>Sales, Orders, dan Products mengikuti batas backend maksimal 10.000 baris.</p></div>
      <div className="report-export__actions">
        {(['sales', 'orders', 'products'] as const).map((kind) => <button key={kind} type="button" disabled={exporting !== null || !filters.from || !filters.to} onClick={() => void exportReport(kind)}>
          {exporting === kind ? 'Menyiapkan...' : `Unduh ${kind === 'sales' ? 'Sales' : kind === 'orders' ? 'Orders' : 'Products'} CSV`}
        </button>)}
      </div>
      {exportError ? <p className="form-error" role="alert">{exportError}</p> : null}
      {exportMessage ? <p className="success-message" role="status">{exportMessage}</p> : null}
    </section>

    {loading ? <div className="panel-card state-card" role="status">Memuat laporan...</div> : null}
    {!loading && error ? <div className="panel-card form-error report-error" role="alert">{error}<button type="button" onClick={() => setRetry((value) => value + 1)}>Coba lagi</button></div> : null}
    {!loading && !error && report ? <>
      <div className="report-periods">
        <article className="panel-card"><p className="eyebrow">Periode berjalan</p><strong>{periodLabel(report.periods.current)}</strong></article>
        <article className="panel-card"><p className="eyebrow">Periode pembanding</p><strong>{periodLabel(report.periods.previous)}</strong></article>
      </div>
      {allMetricsAreZero(report) ? <p className="report-empty-note" role="status">Belum ada aktivitas pada kedua periode. Nilai laporan tetap ditampilkan sebagai 0.</p> : null}
      <MetricGroup title="Sales" metrics={report.metrics.sales} labels={salesLabels} moneyKeys={new Set(['product_gross_amount', 'verified_payment_amount', 'processed_refund_amount', 'net_receipts_amount'])} />
      <MetricGroup title="Orders" metrics={{ total_orders: report.metrics.orders.total_orders }} labels={{ total_orders: 'Total pesanan' }} moneyKeys={new Set()} />
      <section className="panel-card report-statuses"><h3>Pesanan berdasarkan status saat ini</h3><div className="report-metric-grid">
        {Object.entries(report.metrics.orders.by_status).map(([status, value]) => <MetricCard key={status} label={statusLabels[status] ?? status} value={value} money={false} />)}
      </div></section>
      <MetricGroup title="Products" metrics={report.metrics.products} labels={productLabels} moneyKeys={new Set(['gross_product_amount', 'processed_refund_amount'])} />
      <SeriesTable title="Sales — periode berjalan" rows={report.series.sales.current} kind="sales" />
      <SeriesTable title="Sales — periode pembanding" rows={report.series.sales.previous} kind="sales" />
      <SeriesTable title="Orders — periode berjalan" rows={report.series.orders.current} kind="orders" />
      <SeriesTable title="Orders — periode pembanding" rows={report.series.orders.previous} kind="orders" />
      <p className="report-data-note">Penerimaan bersih bukan profit atau margin. Agregat dapat mencerminkan perubahan data yang terjadi selama beberapa query laporan berlangsung.</p>
    </> : null}
  </section>
}

function MetricGroup({
  title,
  metrics,
  labels,
  moneyKeys,
}: {
  title: string
  metrics: Record<string, ComparedValue>
  labels: Record<string, string>
  moneyKeys: Set<string>
}) {
  return <section className="panel-card report-metric-group"><h3>{title}</h3><div className="report-metric-grid">
    {Object.entries(metrics).map(([key, value]) => <MetricCard key={key} label={labels[key] ?? key} value={value} money={moneyKeys.has(key)} />)}
  </div></section>
}

function MetricCard({ label, value, money }: { label: string; value: ComparedValue; money: boolean }) {
  return <article className="report-metric-card">
    <h4>{label}</h4>
    <dl>
      <div><dt>Saat ini</dt><dd>{formatNumber(value.current, money)}</dd></div>
      <div><dt>Pembanding</dt><dd>{formatNumber(value.previous, money)}</dd></div>
      <div><dt>Perubahan</dt><dd>{formatNumber(value.delta, money)}</dd></div>
      <div><dt>Perubahan persentase</dt><dd>{value.percentage_delta === null ? 'Persentase tidak tersedia' : `${percentageFormatter.format(value.percentage_delta)}%`}</dd></div>
    </dl>
  </article>
}

function SeriesTable({ title, rows, kind }: { title: string; rows: SalesSeriesRow[] | OrdersSeriesRow[]; kind: 'sales' | 'orders' }) {
  return <section className="panel-card report-series"><h3>{title}</h3>{rows.length === 0 ? <p className="state-card">Tidak ada bucket pada periode ini.</p> : <div className="table-scroll"><table>
    {kind === 'sales' ? <>
      <thead><tr><th>Periode</th><th>Pesanan</th><th>Qty produk</th><th>Bruto produk</th><th>Pembayaran</th><th>Refund</th><th>Penerimaan bersih</th></tr></thead>
      <tbody>{(rows as SalesSeriesRow[]).map((row) => <tr key={row.bucket}><th scope="row">{row.bucket}</th><td>{numberFormatter.format(row.orders_count)}</td><td>{numberFormatter.format(row.products_quantity)}</td><td>{formatNumber(row.product_gross_amount, true)}</td><td>{formatNumber(row.verified_payment_amount, true)}</td><td>{formatNumber(row.processed_refund_amount, true)}</td><td>{formatNumber(row.net_receipts_amount, true)}</td></tr>)}</tbody>
    </> : <>
      <thead><tr><th>Periode</th><th>Total</th>{Object.keys((rows[0] as OrdersSeriesRow).by_status).map((status) => <th key={status}>{statusLabels[status] ?? status}</th>)}</tr></thead>
      <tbody>{(rows as OrdersSeriesRow[]).map((row) => <tr key={row.period}><th scope="row">{row.period}</th><td>{numberFormatter.format(row.total_orders)}</td>{Object.keys(row.by_status).map((status) => <td key={status}>{numberFormatter.format(row.by_status[status])}</td>)}</tr>)}</tbody>
    </>}
  </table></div>}</section>
}
