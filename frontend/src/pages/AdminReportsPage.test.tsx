import { render, screen, waitFor } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { MemoryRouter } from 'react-router-dom'
import { AdminReportsPage } from './AdminReportsPage'
import { ApiError } from '../services/api'
import { reportsService } from '../services/reportsService'
import type { AnalyticsReport, ComparedValue } from '../types/reports'

vi.mock('../services/reportsService', () => ({ reportsService: {
  analytics: vi.fn(),
  dashboard: vi.fn(),
  exportCsv: vi.fn(),
} }))

vi.mock('../utils/reportPeriod', () => ({
  witaToday: () => '2026-11-28',
  validateReportPeriod: (from: string, to: string) => {
    if (!from || !to) return 'Tanggal mulai dan tanggal akhir wajib diisi.'
    if (from > to) return 'Tanggal mulai tidak boleh setelah tanggal akhir.'
    if ((Date.parse(`${to}T00:00:00Z`) - Date.parse(`${from}T00:00:00Z`)) / 86_400_000 + 1 > 366) return 'Rentang laporan maksimal 366 hari kalender.'
    return null
  },
}))

const compared = (current: number, previous: number, percentage: number | null): ComparedValue => ({
  current,
  previous,
  delta: current - previous,
  percentage_delta: percentage,
})

const report: AnalyticsReport = {
  periods: {
    current: { from: '2026-11-28', to: '2026-11-28', timezone: 'Asia/Makassar' },
    previous: { from: '2026-11-27', to: '2026-11-27', timezone: 'Asia/Makassar' },
  },
  group_by: 'day',
  metrics: {
    sales: {
      orders_count: compared(4, 2, 100),
      products_quantity: compared(8, 4, 100),
      product_gross_amount: compared(12000, 6000, 100),
      verified_payment_amount: compared(15000, 10000, 50),
      processed_refund_amount: compared(1000, 1000, 0),
      net_receipts_amount: compared(14000, 9000, 55.555556),
    },
    orders: {
      total_orders: compared(4, 2, 100),
      by_status: { awaiting_payment: compared(1, 0, null), processing: compared(2, 1, 100), shipped: compared(1, 1, 0), completed: compared(0, 0, null), cancelled: compared(0, 0, null) },
    },
    products: {
      total_quantity: compared(8, 4, 100),
      gross_product_amount: compared(12000, 6000, 100),
      processed_refund_amount: compared(1000, 1000, 0),
      total_products_sold: compared(2, 1, 100),
    },
  },
  series: {
    sales: {
      current: [{ bucket: '2026-11-28', orders_count: 4, products_quantity: 8, product_gross_amount: 12000, verified_payment_amount: 15000, processed_refund_amount: 1000, net_receipts_amount: 14000 }],
      previous: [{ bucket: '2026-11-27', orders_count: 2, products_quantity: 4, product_gross_amount: 6000, verified_payment_amount: 10000, processed_refund_amount: 1000, net_receipts_amount: 9000 }],
    },
    orders: {
      current: [{ period: '2026-11-28', total_orders: 4, by_status: { awaiting_payment: 1, processing: 2, shipped: 1, completed: 0, cancelled: 0 } }],
      previous: [{ period: '2026-11-27', total_orders: 2, by_status: { awaiting_payment: 0, processing: 1, shipped: 1, completed: 0, cancelled: 0 } }],
    },
  },
}

function renderPage() {
  return render(<MemoryRouter><AdminReportsPage /></MemoryRouter>)
}

describe('AdminReportsPage', () => {
  beforeEach(() => {
    vi.mocked(reportsService.analytics).mockReset().mockResolvedValue({ success: true, data: report, message: 'OK' })
    vi.mocked(reportsService.exportCsv).mockReset()
  })

  it('loads default WITA date filters and displays period metrics and separate series', async () => {
    renderPage()
    expect(await screen.findByText('Periode berjalan')).toBeInTheDocument()
    expect(reportsService.analytics).toHaveBeenCalledWith({ from: '2026-11-28', to: '2026-11-28', group_by: 'day' })
    expect(screen.getByText('2026-11-27 – 2026-11-27 (Asia/Makassar)')).toBeInTheDocument()
    expect(screen.getAllByText('Persentase tidak tersedia').length).toBeGreaterThan(0)
    expect(screen.getByText('55,555556%')).toBeInTheDocument()
    expect(screen.getAllByText('Penerimaan bersih').length).toBeGreaterThan(0)
    expect(screen.getByText(/bukan profit atau margin/i)).toBeInTheDocument()
    expect(screen.getByRole('heading', { name: 'Sales — periode berjalan' })).toBeInTheDocument()
    expect(screen.getByRole('heading', { name: 'Sales — periode pembanding' })).toBeInTheDocument()
    const currentTable = screen.getByRole('heading', { name: 'Sales — periode berjalan' }).parentElement
    expect(currentTable).not.toHaveTextContent('Perubahan')
  })

  it('applies valid dates and grouping while rejecting invalid ranges before requesting', async () => {
    const user = userEvent.setup()
    renderPage()
    await screen.findByText('Periode berjalan')

    await user.clear(screen.getByLabelText('Dari tanggal (WITA)'))
    await user.type(screen.getByLabelText('Dari tanggal (WITA)'), '2026-10-01')
    await user.clear(screen.getByLabelText('Sampai tanggal (WITA)'))
    await user.type(screen.getByLabelText('Sampai tanggal (WITA)'), '2026-10-31')
    await user.selectOptions(screen.getByLabelText('Pengelompokan'), 'month')
    await user.click(screen.getByRole('button', { name: 'Terapkan filter' }))
    await waitFor(() => expect(reportsService.analytics).toHaveBeenLastCalledWith({ from: '2026-10-01', to: '2026-10-31', group_by: 'month' }))

    const requests = vi.mocked(reportsService.analytics).mock.calls.length
    await user.clear(screen.getByLabelText('Dari tanggal (WITA)'))
    await user.type(screen.getByLabelText('Dari tanggal (WITA)'), '2027-01-01')
    await user.click(screen.getByRole('button', { name: 'Terapkan filter' }))
    expect(screen.getByRole('alert')).toHaveTextContent('Tanggal mulai tidak boleh setelah tanggal akhir.')
    expect(reportsService.analytics).toHaveBeenCalledTimes(requests)
  })

  it('shows loading and a retry action after an API failure', async () => {
    vi.mocked(reportsService.analytics).mockImplementationOnce(() => new Promise(() => undefined))
    const pending = renderPage()
    expect(screen.getByRole('status')).toHaveTextContent('Memuat laporan')
    pending.unmount()
    vi.mocked(reportsService.analytics).mockRejectedValueOnce(new ApiError('Laporan gagal.', 422, 'REPORT_DATE_INVALID'))
    renderPage()
    expect(await screen.findByRole('alert')).toHaveTextContent('Laporan gagal.')
    vi.mocked(reportsService.analytics).mockResolvedValueOnce({ success: true, data: report, message: 'OK' })
    await userEvent.setup().click(screen.getByRole('button', { name: 'Coba lagi' }))
    expect(await screen.findByText('Periode berjalan')).toBeInTheDocument()
  })

  it('handles unauthenticated and forbidden errors with user-safe messages', async () => {
    vi.mocked(reportsService.analytics).mockRejectedValueOnce(new ApiError('expired', 401, 'AUTHENTICATION_REQUIRED'))
    const first = renderPage()
    expect(await screen.findByRole('alert')).toHaveTextContent('Sesi berakhir. Silakan masuk kembali.')
    first.unmount()

    vi.mocked(reportsService.analytics).mockRejectedValueOnce(new ApiError('internal details', 403, 'FORBIDDEN'))
    renderPage()
    expect(await screen.findByRole('alert')).toHaveTextContent('Akses ditolak. Halaman ini hanya untuk admin.')
    expect(screen.queryByText('internal details')).not.toBeInTheDocument()
  })

  it('keeps zero values visible when the successful result contains no activity', async () => {
    const zeroReport = structuredClone(report)
    Object.values(zeroReport.metrics.sales).forEach((value) => Object.assign(value, compared(0, 0, null)))
    Object.values(zeroReport.metrics.orders.by_status).forEach((value) => Object.assign(value, compared(0, 0, null)))
    Object.assign(zeroReport.metrics.orders.total_orders, compared(0, 0, null))
    Object.values(zeroReport.metrics.products).forEach((value) => Object.assign(value, compared(0, 0, null)))
    vi.mocked(reportsService.analytics).mockResolvedValueOnce({ success: true, data: zeroReport, message: 'OK' })
    renderPage()
    expect(await screen.findByText('Belum ada aktivitas pada kedua periode. Nilai laporan tetap ditampilkan sebagai 0.')).toBeInTheDocument()
    expect(screen.getAllByText('0')).not.toHaveLength(0)
  })

  it('downloads only the successful CSV and displays backend export-limit errors', async () => {
    const user = userEvent.setup()
    const blob = new Blob(['\uFEFFcsv'], { type: 'text/csv; charset=utf-8' })
    vi.mocked(reportsService.exportCsv).mockResolvedValueOnce({ blob, filename: 'sales-day-2026-11-28-to-2026-11-28.csv' })
    const createUrl = vi.fn(() => 'blob:report')
    const revokeUrl = vi.fn()
    Object.defineProperty(URL, 'createObjectURL', { configurable: true, value: createUrl })
    Object.defineProperty(URL, 'revokeObjectURL', { configurable: true, value: revokeUrl })
    let downloadedName = ''
    const click = vi.spyOn(HTMLAnchorElement.prototype, 'click').mockImplementation(function (this: HTMLAnchorElement) {
      downloadedName = this.download
    })

    renderPage()
    await screen.findByText('Periode berjalan')
    await user.click(screen.getByRole('button', { name: 'Unduh Sales CSV' }))
    await waitFor(() => expect(downloadedName).toBe('sales-day-2026-11-28-to-2026-11-28.csv'))
    expect(createUrl).toHaveBeenCalledWith(blob)
    expect(reportsService.exportCsv).toHaveBeenCalledWith('sales', { from: '2026-11-28', to: '2026-11-28', group_by: 'day' }, 'day')
    expect(await screen.findByRole('status')).toHaveTextContent('berhasil disiapkan')

    vi.mocked(reportsService.exportCsv).mockRejectedValueOnce(new ApiError('Ekspor melewati batas.', 422, 'export_limit_exceeded'))
    await user.click(screen.getByRole('button', { name: 'Unduh Orders CSV' }))
    expect(await screen.findByRole('alert')).toHaveTextContent('Ekspor melewati batas.')
    expect(click).toHaveBeenCalledTimes(1)
    await waitFor(() => expect(revokeUrl).toHaveBeenCalledWith('blob:report'))
    click.mockRestore()
    delete (URL as unknown as { createObjectURL?: unknown }).createObjectURL
    delete (URL as unknown as { revokeObjectURL?: unknown }).revokeObjectURL
  })
})
