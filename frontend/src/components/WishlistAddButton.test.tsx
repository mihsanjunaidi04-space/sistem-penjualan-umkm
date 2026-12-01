import { render, screen } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { MemoryRouter } from 'react-router-dom'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { WishlistAddButton } from './WishlistAddButton'
import { ProductCard } from '../pages/CatalogPage'
import { useAuth } from '../app/AuthProvider'
import { wishlistService } from '../services/wishlistService'
import type { Product } from '../types/catalog'

vi.mock('../app/AuthProvider', () => ({ useAuth: vi.fn() }))
vi.mock('../services/wishlistService', () => ({ wishlistService: { list: vi.fn(), add: vi.fn(), remove: vi.fn() } }))

const product: Product = {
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
  category: { id: 2, name: 'Minuman', slug: 'minuman' },
  images: [],
}

describe('WishlistAddButton', () => {
  beforeEach(() => {
    vi.mocked(useAuth).mockReturnValue({ user: { role: 'customer' } } as ReturnType<typeof useAuth>)
    vi.mocked(wishlistService.add).mockResolvedValue({ success: true, data: { item: { id: 1 } as never }, message: 'Produk sudah ada di wishlist.' })
  })

  it('adds from the catalog card and presents the idempotent duplicate result', async () => {
    const user = userEvent.setup()
    render(<MemoryRouter><ProductCard product={product} /></MemoryRouter>)

    await user.click(screen.getByRole('button', { name: 'Simpan ke wishlist' }))

    expect(wishlistService.add).toHaveBeenCalledWith(product.id)
    expect(await screen.findByRole('status')).toHaveTextContent('Produk sudah ada di wishlist.')
  })

  it('offers login instead of an unauthenticated add request', () => {
    vi.mocked(useAuth).mockReturnValue({ user: null } as ReturnType<typeof useAuth>)
    render(<MemoryRouter><WishlistAddButton product={product} /></MemoryRouter>)

    expect(screen.getByRole('link', { name: 'Login untuk simpan' })).toHaveAttribute('href', '/login')
    expect(screen.queryByRole('button', { name: 'Simpan ke wishlist' })).not.toBeInTheDocument()
  })
})
