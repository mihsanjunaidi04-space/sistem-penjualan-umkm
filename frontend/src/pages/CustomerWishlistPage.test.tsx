import { render, screen, waitFor, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { MemoryRouter } from 'react-router-dom'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { CustomerWishlistPage } from './CustomerWishlistPage'
import { ApiError } from '../services/api'
import { wishlistService } from '../services/wishlistService'
import type { WishlistItem, WishlistResponse } from '../types/wishlist'

vi.mock('../services/wishlistService', () => ({ wishlistService: { list: vi.fn(), add: vi.fn(), remove: vi.fn() } }))

const item = (overrides: Partial<WishlistItem> = {}): WishlistItem => ({
  id: 91,
  created_at: '2026-11-27T02:00:00.000Z',
  available: true,
  product: {
    id: 12,
    name: 'Teh Melati',
    slug: 'teh-melati',
    sku: 'TEH-12',
    description: null,
    price: 12500,
    stock_on_hand: 5,
    reserved_stock: 1,
    available_stock: 4,
    is_active: true,
    category_active: true,
    images: [{ id: 3, alt_text: null, position: 0, url: '/products/teh-melati/images/3' }],
  },
  ...overrides,
})

const response = (items: WishlistItem[]): WishlistResponse => ({ success: true, data: { items }, message: 'Wishlist berhasil diambil.' })

function deferred<T>() {
  let resolve!: (value: T) => void
  const promise = new Promise<T>((resolvePromise) => { resolve = resolvePromise })
  return { promise, resolve }
}

describe('CustomerWishlistPage', () => {
  beforeEach(() => {
    vi.mocked(wishlistService.list).mockResolvedValue(response([item()]))
    vi.mocked(wishlistService.remove).mockResolvedValue()
  })

  it('shows loading until the wishlist request completes', async () => {
    const pending = deferred<WishlistResponse>()
    vi.mocked(wishlistService.list).mockReturnValueOnce(pending.promise)
    render(<MemoryRouter><CustomerWishlistPage /></MemoryRouter>)

    expect(screen.getByRole('status')).toHaveTextContent('Memuat wishlist...')
    pending.resolve(response([]))
    expect(await screen.findByText('Wishlist masih kosong')).toBeInTheDocument()
  })

  it('shows the empty state and a catalog link', async () => {
    vi.mocked(wishlistService.list).mockResolvedValueOnce(response([]))
    render(<MemoryRouter><CustomerWishlistPage /></MemoryRouter>)

    expect(await screen.findByText('Wishlist masih kosong')).toBeInTheDocument()
    expect(screen.getByRole('link', { name: 'Lihat katalog' })).toHaveAttribute('href', '/catalog')
  })

  it('renders current catalog price and stock and removes an item', async () => {
    const user = userEvent.setup()
    render(<MemoryRouter><CustomerWishlistPage /></MemoryRouter>)

    const card = await screen.findByRole('article')
    expect(within(card).getByText('SKU: TEH-12')).toBeInTheDocument()
    expect(within(card).getByText(/Rp\s*12\.500/)).toBeInTheDocument()
    expect(within(card).getByText('Stok tersedia 4')).toBeInTheDocument()
    expect(within(card).getByRole('img', { name: 'Teh Melati' })).toHaveAttribute('src', '/products/teh-melati/images/3')

    await user.click(within(card).getByRole('button', { name: 'Hapus dari wishlist' }))
    await waitFor(() => expect(wishlistService.remove).toHaveBeenCalledWith(91))
    expect(await screen.findByText('Wishlist masih kosong')).toBeInTheDocument()
  })

  it('marks inactive items unavailable while still allowing removal', async () => {
    const inactive = item({ available: false, product: { ...item().product, is_active: false, images: [] } })
    vi.mocked(wishlistService.list).mockResolvedValueOnce(response([inactive]))
    render(<MemoryRouter><CustomerWishlistPage /></MemoryRouter>)

    const card = await screen.findByRole('article')
    expect(within(card).getByText('Tidak tersedia')).toBeInTheDocument()
    expect(within(card).getByRole('button', { name: 'Hapus dari wishlist' })).toBeEnabled()
    expect(within(card).queryByRole('link', { name: 'Teh Melati' })).not.toBeInTheDocument()
  })

  it('hides stale items after a load or removal error and allows retry', async () => {
    const user = userEvent.setup()
    vi.mocked(wishlistService.list)
      .mockResolvedValueOnce(response([item()]))
      .mockResolvedValueOnce(response([]))
    vi.mocked(wishlistService.remove).mockRejectedValueOnce(new ApiError('Hasil penghapusan belum dapat dipastikan.', 503))
    render(<MemoryRouter><CustomerWishlistPage /></MemoryRouter>)

    const card = await screen.findByRole('article')
    await user.click(within(card).getByRole('button', { name: 'Hapus dari wishlist' }))
    expect(await screen.findByRole('alert')).toHaveTextContent('Hasil penghapusan belum dapat dipastikan.')
    expect(screen.queryByRole('article')).not.toBeInTheDocument()

    await user.click(screen.getByRole('button', { name: 'Coba lagi' }))
    expect(await screen.findByText('Wishlist masih kosong')).toBeInTheDocument()
    expect(wishlistService.list).toHaveBeenCalledTimes(2)
  })

  it('shows unauthorized API errors without rendering prior items', async () => {
    vi.mocked(wishlistService.list).mockRejectedValueOnce(new ApiError('Sesi berakhir.', 401))
    render(<MemoryRouter><CustomerWishlistPage /></MemoryRouter>)

    expect(await screen.findByRole('alert')).toHaveTextContent('Sesi berakhir.')
    expect(screen.queryByRole('article')).not.toBeInTheDocument()
  })
})
