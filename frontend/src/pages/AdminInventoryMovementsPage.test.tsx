import { act, render, screen, waitFor, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { AdminInventoryMovementsPage } from './AdminInventoryMovementsPage'
import { ApiError } from '../services/api'
import { catalogService } from '../services/catalogService'
import { inventoryMovementService } from '../services/inventoryMovementService'
import type { InventoryMovement, InventoryMovementListResponse } from '../types/inventoryMovement'

vi.mock('../services/catalogService', () => ({
  catalogService: { adminListProducts: vi.fn() },
}))

vi.mock('../services/inventoryMovementService', () => ({
  inventoryMovementService: { list: vi.fn() },
}))

const productOptions = {
  data: {
    products: [{
      id: 21,
      name: 'Teh Melati',
      slug: 'teh-melati',
      sku: 'TEH-21',
      description: null,
      price: 10000,
      stock_on_hand: 30,
      reserved_stock: 4,
      available_stock: 26,
      is_active: true,
      category: { id: 3, name: 'Minuman', slug: 'minuman' },
      images: [],
    }],
  },
}

const movement = (overrides: Partial<InventoryMovement> = {}): InventoryMovement => ({
  id: 501,
  product: { id: 21, name: 'Teh Melati', sku: 'TEH-21' },
  movement_type: 'stock_in',
  quantity: 8,
  stock_before: 22,
  stock_after: 30,
  notes: 'Restock toko',
  reference: 'PO-501',
  created_by: { id: 7, name: 'Admin Toko' },
  created_at: '2026-11-25T14:00:00.000Z',
  ...overrides,
})

const response = (movements: InventoryMovement[], page = 1, totalPages = 1, totalCount = movements.length): InventoryMovementListResponse => ({
  success: true,
  data: {
    movements,
    pagination: { page, per_page: 20, total_count: totalCount, total_pages: totalPages },
  },
  message: 'Riwayat stok berhasil dimuat.',
})

function deferred<T>() {
  let resolve!: (value: T) => void
  let reject!: (reason: unknown) => void
  const promise = new Promise<T>((resolvePromise, rejectPromise) => {
    resolve = resolvePromise
    reject = rejectPromise
  })
  return { promise, resolve, reject }
}

describe('AdminInventoryMovementsPage', () => {
  beforeEach(() => {
    vi.mocked(catalogService.adminListProducts).mockResolvedValue(productOptions as never)
    vi.mocked(inventoryMovementService.list).mockResolvedValue(response([movement()]))
  })

  it('shows loading while the request is pending, then renders the movement details and no edit/delete actions', async () => {
    const pending = deferred<InventoryMovementListResponse>()
    vi.mocked(inventoryMovementService.list).mockReturnValueOnce(pending.promise)
    render(<AdminInventoryMovementsPage />)

    expect(screen.getByText('Memuat riwayat stok...')).toBeInTheDocument()
    await act(async () => pending.resolve(response([movement()])))

    const row = await screen.findByRole('row', { name: /teh melati/i })
    expect(within(row).getByText('Stok fisik masuk')).toBeInTheDocument()
    expect(within(row).getByText('+8')).toBeInTheDocument()
    expect(within(row).getByText('22')).toBeInTheDocument()
    expect(within(row).getByText('30')).toBeInTheDocument()
    expect(within(row).getByText('Restock toko')).toBeInTheDocument()
    expect(within(row).getByText(/admin toko/i)).toBeInTheDocument()
    expect(within(row).getByText(/nov 2026/i)).toBeInTheDocument()
    expect(screen.queryByRole('button', { name: /edit|hapus|delete/i })).not.toBeInTheDocument()
    expect(screen.queryByText(/@|\+62|token|alamat/i)).not.toBeInTheDocument()
    expect(screen.queryByText('Memuat riwayat stok...')).not.toBeInTheDocument()
  })

  it('shows an empty state when no movements match the request', async () => {
    vi.mocked(inventoryMovementService.list).mockResolvedValueOnce(response([]))
    render(<AdminInventoryMovementsPage />)

    expect(await screen.findByText('Tidak ada pergerakan stok untuk filter ini.')).toBeInTheDocument()
  })

  it('displays a forbidden API error without exposing sensitive details', async () => {
    vi.mocked(inventoryMovementService.list).mockRejectedValueOnce(new ApiError('Akses ditolak.', 403, 'FORBIDDEN'))
    render(<AdminInventoryMovementsPage />)

    expect(await screen.findByRole('alert')).toHaveTextContent('Akses ditolak.')
    expect(screen.queryByRole('table')).not.toBeInTheDocument()
    expect(screen.queryByText(/email|telepon|token|rekening/i)).not.toBeInTheDocument()
  })

  it('sends selected product, movement type, and WITA dates as filters', async () => {
    const user = userEvent.setup()
    render(<AdminInventoryMovementsPage />)
    await screen.findByRole('row', { name: /teh melati/i })

    await user.selectOptions(screen.getByLabelText('Produk'), '21')
    await user.selectOptions(screen.getByLabelText('Tipe movement'), 'stock_out')
    await user.type(screen.getByLabelText('Dari tanggal (WITA)'), '2026-11-01')
    await user.type(screen.getByLabelText('Sampai tanggal (WITA)'), '2026-11-25')
    await user.click(screen.getByRole('button', { name: 'Terapkan filter' }))

    await waitFor(() => expect(inventoryMovementService.list).toHaveBeenCalledTimes(2))
    expect(inventoryMovementService.list).toHaveBeenLastCalledWith({
      product_id: 21,
      movement_type: 'stock_out',
      from: '2026-11-01',
      to: '2026-11-25',
      page: 1,
      per_page: 20,
    })
  })

  it('loads the next page and resets pagination to page one when a filter changes', async () => {
    const user = userEvent.setup()
    vi.mocked(inventoryMovementService.list)
      .mockResolvedValueOnce(response([movement()], 1, 3, 41))
      .mockResolvedValueOnce(response([movement({ id: 502, quantity: -2, movement_type: 'stock_out' })], 2, 3, 41))
      .mockResolvedValue(response([movement()], 1, 2, 21))
    render(<AdminInventoryMovementsPage />)
    await screen.findByRole('row', { name: /teh melati/i })
    expect(screen.getByText(/halaman 1 dari 3.*41 movement/i)).toBeInTheDocument()

    await user.click(screen.getByRole('button', { name: 'Berikutnya' }))
    await waitFor(() => expect(inventoryMovementService.list).toHaveBeenCalledTimes(2))
    await waitFor(() => expect(screen.getByText(/halaman 2 dari 3.*41 movement/i)).toBeInTheDocument())
    expect(inventoryMovementService.list).toHaveBeenNthCalledWith(2, { page: 2, per_page: 20 })

    await user.selectOptions(screen.getByLabelText('Produk'), '21')
    await user.click(screen.getByRole('button', { name: 'Terapkan filter' }))
    await waitFor(() => expect(inventoryMovementService.list).toHaveBeenCalledTimes(3))
    expect(inventoryMovementService.list).toHaveBeenLastCalledWith({ product_id: 21, page: 1, per_page: 20 })
    await waitFor(() => expect(screen.getByText(/halaman 1 dari 2.*21 movement/i)).toBeInTheDocument())
  })

  it('hides prior results when a filtered request fails', async () => {
    const user = userEvent.setup()
    vi.mocked(inventoryMovementService.list)
      .mockResolvedValueOnce(response([movement({ product: { id: 21, name: 'Hasil Sebelumnya', sku: 'OLD' } })]))
      .mockRejectedValueOnce(new ApiError('Filter gagal dimuat.', 422, 'INVALID_FILTER'))
    render(<AdminInventoryMovementsPage />)
    await screen.findByRole('row', { name: /hasil sebelumnya/i })

    await user.selectOptions(screen.getByLabelText('Tipe movement'), 'stock_out')
    await user.click(screen.getByRole('button', { name: 'Terapkan filter' }))

    expect(await screen.findByRole('alert')).toHaveTextContent('Filter gagal dimuat.')
    expect(screen.queryByRole('row', { name: /hasil sebelumnya/i })).not.toBeInTheDocument()
    expect(screen.queryByText('Memuat riwayat stok...')).not.toBeInTheDocument()
  })

  it('does not allow an older request to overwrite the latest filter result', async () => {
    const user = userEvent.setup()
    const requestA = deferred<InventoryMovementListResponse>()
    const requestB = deferred<InventoryMovementListResponse>()
    vi.mocked(inventoryMovementService.list)
      .mockReturnValueOnce(requestA.promise)
      .mockReturnValueOnce(requestB.promise)
    render(<AdminInventoryMovementsPage />)
    await waitFor(() => expect(inventoryMovementService.list).toHaveBeenCalledTimes(1))

    await user.selectOptions(screen.getByLabelText('Tipe movement'), 'stock_out')
    await user.click(screen.getByRole('button', { name: 'Terapkan filter' }))
    await waitFor(() => expect(inventoryMovementService.list).toHaveBeenCalledTimes(2))

    await act(async () => requestB.resolve(response([movement({ id: 602, product: { id: 21, name: 'Hasil Terbaru', sku: 'NEW' } })])))
    expect(await screen.findByRole('row', { name: /hasil terbaru/i })).toBeInTheDocument()
    await act(async () => requestA.resolve(response([movement({ id: 601, product: { id: 21, name: 'Hasil Lama', sku: 'OLD' } })])))

    expect(screen.getByRole('row', { name: /hasil terbaru/i })).toBeInTheDocument()
    expect(screen.queryByRole('row', { name: /hasil lama/i })).not.toBeInTheDocument()
    expect(inventoryMovementService.list).toHaveBeenLastCalledWith({ movement_type: 'stock_out', page: 1, per_page: 20 })
  })
})
