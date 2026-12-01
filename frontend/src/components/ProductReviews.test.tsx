import { render, screen } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { ProductReviews } from './ProductReviews'
import { reviewService } from '../services/reviewService'
import type { PublicReviewResponse } from '../types/review'

vi.mock('../services/reviewService', () => ({ reviewService: { publicForProduct: vi.fn() } }))

const response: PublicReviewResponse = { success: true, data: { product: { slug: 'kopi', rating_average: 4.5, rating_count: 2 }, reviews: [{ id: 1, rating: 5, comment: '<script>alert(1)</script>', created_at: '2026-11-22T00:00:00Z', verified_purchase: true, author_label: 'Pembeli terverifikasi' }], pagination: { page: 1, per_page: 10, total_count: 2, total_pages: 1 } }, message: 'OK' }

describe('ProductReviews', () => {
  beforeEach(() => { vi.mocked(reviewService.publicForProduct).mockResolvedValue(response) })

  it('renders anonymous review text as text and displays the aggregate', async () => {
    render(<ProductReviews slug="kopi" />)
    expect(await screen.findByText('Pembeli terverifikasi')).toBeInTheDocument()
    expect(screen.getByLabelText('Ringkasan rating')).toHaveTextContent('4,50 / 5 · 2 ulasan')
    expect(screen.getByText('<script>alert(1)</script>')).toBeInTheDocument()
    expect(document.querySelector('script')).not.toBeInTheDocument()
    expect(reviewService.publicForProduct).toHaveBeenCalledWith('kopi', 1)
  })

  it('has an accessible empty state', async () => {
    vi.mocked(reviewService.publicForProduct).mockResolvedValueOnce({ ...response, data: { ...response.data, reviews: [], product: { ...response.data.product, rating_average: 0, rating_count: 0 } } })
    render(<ProductReviews slug="kopi" />)
    expect(await screen.findByText('Belum ada ulasan untuk produk ini.')).toBeInTheDocument()
  })

  it('loads later public review pages on request', async () => {
    const user = userEvent.setup()
    vi.mocked(reviewService.publicForProduct).mockResolvedValueOnce({ ...response, data: { ...response.data, pagination: { ...response.data.pagination, total_pages: 2 } } })
    render(<ProductReviews slug="kopi" />)
    await screen.findByText('<script>alert(1)</script>')
    await user.click(screen.getByRole('button', { name: 'Berikutnya' }))
    expect(reviewService.publicForProduct).toHaveBeenLastCalledWith('kopi', 2)
  })
})
