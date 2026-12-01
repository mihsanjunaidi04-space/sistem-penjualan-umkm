import { beforeEach, describe, expect, it, vi } from 'vitest'
import api, { ApiError } from './api'
import { csvFilename, reportsService } from './reportsService'

vi.mock('./api', async (importOriginal) => {
  const actual = await importOriginal<typeof import('./api')>()
  return { ...actual, default: { get: vi.fn() } }
})

const filters = { from: '2026-11-01', to: '2026-11-30' }

describe('reportsService', () => {
  beforeEach(() => vi.mocked(api.get).mockReset())

  it('uses the documented analytics query parameters', async () => {
    vi.mocked(api.get).mockResolvedValueOnce({ success: true } as never)
    await reportsService.analytics({ ...filters, group_by: 'month' })
    expect(api.get).toHaveBeenCalledWith('/admin/reports/analytics', {
      params: { ...filters, group_by: 'month' },
    })
  })

  it('uses the documented dashboard period parameters', async () => {
    vi.mocked(api.get).mockResolvedValueOnce({ success: true } as never)
    await reportsService.dashboard(filters)
    expect(api.get).toHaveBeenCalledWith('/admin/reports/dashboard', { params: filters })
  })

  it('downloads CSV with grouping only for Sales and Orders', async () => {
    const blob = new Blob(['\uFEFFbucket\r\n'], { type: 'text/csv; charset=utf-8' })
    vi.mocked(api.get).mockResolvedValue(blob as never)

    await expect(reportsService.exportCsv('sales', filters, 'month')).resolves.toEqual({
      blob,
      filename: 'sales-month-2026-11-01-to-2026-11-30.csv',
    })
    expect(api.get).toHaveBeenLastCalledWith('/admin/reports/sales.csv', {
      params: { ...filters, group_by: 'month' },
      responseType: 'blob',
      headers: { Accept: 'text/csv' },
    })

    await reportsService.exportCsv('products', filters)
    expect(api.get).toHaveBeenLastCalledWith('/admin/reports/products.csv', {
      params: filters,
      responseType: 'blob',
      headers: { Accept: 'text/csv' },
    })
    expect(csvFilename('orders', filters, 'day')).toBe('orders-day-2026-11-01-to-2026-11-30.csv')
    expect(csvFilename('products', filters)).toBe('products-2026-11-01-to-2026-11-30.csv')
  })

  it('rejects reports outside the allowlist and non-CSV success bodies', async () => {
    await expect(reportsService.exportCsv('inventory' as never, filters)).rejects.toMatchObject({ code: 'REPORT_TYPE_INVALID' })
    expect(api.get).not.toHaveBeenCalled()

    vi.mocked(api.get).mockResolvedValueOnce(new Blob(['not a CSV'], { type: 'application/json' }) as never)
    await expect(reportsService.exportCsv('sales', filters, 'day')).rejects.toBeInstanceOf(ApiError)
    await expect(reportsService.exportCsv('products', filters)).rejects.toMatchObject({ code: 'INVALID_EXPORT_RESPONSE' })
  })
})
