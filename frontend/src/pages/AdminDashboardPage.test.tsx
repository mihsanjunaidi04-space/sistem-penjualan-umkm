import { render, screen } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { MemoryRouter } from 'react-router-dom'
import { AdminDashboardPage } from './AdminDashboardPage'
import { ApiError } from '../services/api'
import { reportsService } from '../services/reportsService'
import type { DashboardSummary } from '../types/reports'

vi.mock('../services/reportsService', () => ({ reportsService: {
  analytics: vi.fn(),
  dashboard: vi.fn(),
  exportCsv: vi.fn(),
} }))

vi.mock('../utils/reportPeriod', () => ({
  witaToday: () => '2026-11-28',
  validateReportPeriod: (from: string, to: string) => from > to ? 'Tanggal mulai tidak boleh setelah tanggal akhir.' : null,
}))

const dashboard: DashboardSummary = {
  period: { from: '2026-11-28', to: '2026-11-28', timezone: 'Asia/Makassar' },
  summary: {
    orders_created: 3,
    verified_payments: { count: 2, amount: 25000 },
    processed_refunds: { count: 1, amount: 5000 },
    net_receipts: 20000,
    products_sold: { quantity: 4, gross_subtotal: 22000 },
    inventory: { stock_on_hand: 18, reserved_stock: 3, available_stock: 15 },
  },
}

function renderPage() {
  return render(<MemoryRouter><AdminDashboardPage /></MemoryRouter>)
}

describe('AdminDashboardPage', () => {
  beforeEach(() => vi.mocked(reportsService.dashboard).mockReset().mockResolvedValue({ success: true, data: dashboard, message: 'OK' }))

  it('loads dashboard summary from M9 API and shows the selected WITA period', async () => {
    renderPage()
    expect(await screen.findByText('Periode: 2026-11-28 – 2026-11-28 (Asia/Makassar)')).toBeInTheDocument()
    expect(reportsService.dashboard).toHaveBeenCalledWith({ from: '2026-11-28', to: '2026-11-28' })
    expect(screen.getByText('Rp 20.000')).toBeInTheDocument()
    expect(screen.getByText('Bukan profit atau margin')).toBeInTheDocument()
    expect(screen.queryByText(/Pesanan menunggu verifikasi: 6|Refund pending: 1/)).not.toBeInTheDocument()
  })

  it('shows loading and a safe retryable API error rather than fabricated metrics', async () => {
    vi.mocked(reportsService.dashboard).mockRejectedValueOnce(new ApiError('Akses ditolak.', 403, 'FORBIDDEN'))
    renderPage()
    expect(await screen.findByRole('alert')).toHaveTextContent('Akses ditolak. Halaman ini hanya untuk admin.')
    expect(screen.queryByText('Rp 20.000')).not.toBeInTheDocument()
    vi.mocked(reportsService.dashboard).mockResolvedValueOnce({ success: true, data: dashboard, message: 'OK' })
    await userEvent.setup().click(screen.getByRole('button', { name: 'Coba lagi' }))
    expect(await screen.findByText('Rp 20.000')).toBeInTheDocument()
  })

  it('keeps zero summary values visible as a valid empty period', async () => {
    const empty = structuredClone(dashboard)
    empty.summary.orders_created = 0
    empty.summary.verified_payments = { count: 0, amount: 0 }
    empty.summary.processed_refunds = { count: 0, amount: 0 }
    empty.summary.net_receipts = 0
    empty.summary.products_sold = { quantity: 0, gross_subtotal: 0 }
    empty.summary.inventory = { stock_on_hand: 0, reserved_stock: 0, available_stock: 0 }
    vi.mocked(reportsService.dashboard).mockResolvedValueOnce({ success: true, data: empty, message: 'OK' })
    renderPage()
    expect(await screen.findByText('Belum ada aktivitas pada periode ini. Nilai tetap ditampilkan sebagai 0.')).toBeInTheDocument()
    expect(screen.getAllByText('0')).not.toHaveLength(0)
  })
})
