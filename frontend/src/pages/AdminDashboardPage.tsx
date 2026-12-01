import { useEffect, useState } from 'react'
import type { FormEvent } from 'react'
import { Link } from 'react-router-dom'
import { ApiError } from '../services/api'
import { reportsService } from '../services/reportsService'
import { validateReportPeriod, witaToday } from '../utils/reportPeriod'
import type { DashboardSummary } from '../types/reports'

const numberFormatter = new Intl.NumberFormat('id-ID', { maximumFractionDigits: 0 })

function money(value: number): string {
  return `Rp ${numberFormatter.format(value)}`
}

function errorMessage(reason: unknown): string {
  if (reason instanceof ApiError) {
    if (reason.status === 401) return 'Sesi berakhir. Silakan masuk kembali.'
    if (reason.status === 403) return 'Akses ditolak. Halaman ini hanya untuk admin.'
    return reason.message
  }
  return reason instanceof Error ? reason.message : 'Dashboard gagal dimuat. Silakan coba lagi.'
}

export function AdminDashboardPage() {
  const today = witaToday()
  const [from, setFrom] = useState(today)
  const [to, setTo] = useState(today)
  const [filters, setFilters] = useState({ from: today, to: today })
  const [dashboard, setDashboard] = useState<DashboardSummary | null>(null)
  const [loading, setLoading] = useState(true)
  const [error, setError] = useState('')
  const [filterError, setFilterError] = useState('')
  const [retry, setRetry] = useState(0)

  useEffect(() => {
    let active = true
    setLoading(true)
    setError('')
    reportsService.dashboard(filters)
      .then((response) => { if (active) setDashboard(response.data) })
      .catch((reason: unknown) => { if (active) { setDashboard(null); setError(errorMessage(reason)) } })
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
    setFilters({ from, to })
  }

  const summary = dashboard?.summary
  const hasActivity = summary && (
    summary.orders_created > 0 || summary.verified_payments.count > 0 || summary.processed_refunds.count > 0 ||
    summary.products_sold.quantity > 0 || summary.inventory.stock_on_hand > 0 || summary.inventory.reserved_stock > 0
  )

  return <section className="admin-dashboard">
    <div className="section-heading">
      <div><p className="eyebrow">Ringkasan M9</p><h2>Dashboard admin</h2><p>Angka transaksi mengikuti periode WITA yang dipilih; stok adalah snapshot saat data diminta.</p></div>
      <Link className="button-secondary" to="/admin/reports">Buka laporan</Link>
    </div>

    <form className="report-filters panel-card" onSubmit={applyFilters} noValidate>
      <label>Dari tanggal (WITA)<input type="date" value={from} onChange={(event) => setFrom(event.target.value)} /></label>
      <label>Sampai tanggal (WITA)<input type="date" value={to} onChange={(event) => setTo(event.target.value)} /></label>
      <button type="submit" disabled={loading}>Terapkan periode</button>
      {filterError ? <p className="form-error report-filter-error" role="alert">{filterError}</p> : null}
    </form>

    {loading ? <div className="panel-card state-card" role="status">Memuat ringkasan dashboard...</div> : null}
    {!loading && error ? <div className="panel-card form-error report-error" role="alert">{error}<button type="button" onClick={() => setRetry((value) => value + 1)}>Coba lagi</button></div> : null}
    {!loading && !error && dashboard && summary ? <>
      <p className="report-period-caption">Periode: {dashboard.period.from} – {dashboard.period.to} ({dashboard.period.timezone})</p>
      {!hasActivity ? <p className="report-empty-note" role="status">Belum ada aktivitas pada periode ini. Nilai tetap ditampilkan sebagai 0.</p> : null}
      <div className="dashboard-summary-grid">
        <SummaryCard label="Pesanan dibuat" value={numberFormatter.format(summary.orders_created)} />
        <SummaryCard label="Pembayaran terverifikasi" value={money(summary.verified_payments.amount)} detail={`${numberFormatter.format(summary.verified_payments.count)} pembayaran`} />
        <SummaryCard label="Refund diproses" value={money(summary.processed_refunds.amount)} detail={`${numberFormatter.format(summary.processed_refunds.count)} refund`} />
        <SummaryCard label="Penerimaan bersih" value={money(summary.net_receipts)} detail="Bukan profit atau margin" />
        <SummaryCard label="Produk terjual" value={numberFormatter.format(summary.products_sold.quantity)} detail={`Bruto ${money(summary.products_sold.gross_subtotal)}`} />
        <SummaryCard label="Stok fisik" value={numberFormatter.format(summary.inventory.stock_on_hand)} detail={`Reserved ${numberFormatter.format(summary.inventory.reserved_stock)}`} />
        <SummaryCard label="Stok tersedia" value={numberFormatter.format(summary.inventory.available_stock)} detail="Snapshot saat diminta" />
      </div>
      <article className="panel-card dashboard-priorities"><p className="eyebrow">Prioritas</p><h3>Aktivitas admin</h3><ul className="plain-list"><li>Verifikasi bukti pembayaran</li><li>Tinjau permintaan pembatalan</li><li>Periksa laporan operasional</li></ul></article>
    </> : null}
  </section>
}

function SummaryCard({ label, value, detail }: { label: string; value: string; detail?: string }) {
  return <article className="panel-card dashboard-summary-card"><h3>{label}</h3><strong>{value}</strong>{detail ? <p>{detail}</p> : null}</article>
}
