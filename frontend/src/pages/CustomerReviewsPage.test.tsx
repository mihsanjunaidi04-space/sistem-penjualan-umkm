import { render, screen, waitFor, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { MemoryRouter } from 'react-router-dom'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { CustomerReviewsPage } from './CustomerReviewsPage'
import { ApiError } from '../services/api'
import { reviewService } from '../services/reviewService'
import type { CustomerReviewResponse, EligibleReviewsResponse, ReviewMutationResponse } from '../types/review'

vi.mock('../services/reviewService', () => ({ reviewService: { eligible: vi.fn(), mine: vi.fn(), create: vi.fn(), update: vi.fn() } }))

const eligibleResponse = (items: EligibleReviewsResponse['data']['items'] = []): EligibleReviewsResponse => ({ success: true, data: { items, pagination: { page: 1, per_page: 20, total_count: items.length, total_pages: items.length ? 1 : 0 } }, message: 'OK' })
const mineResponse = (reviews: CustomerReviewResponse['data']['reviews'] = []): CustomerReviewResponse => ({ success: true, data: { reviews, pagination: { page: 1, per_page: 20, total_count: reviews.length, total_pages: reviews.length ? 1 : 0 } }, message: 'OK' })
const purchase: EligibleReviewsResponse['data']['items'][number] = { order_item_id: 11, order_id: 6, order_number: 'ORD-6', product: { id: 5, name: 'Kopi Lokal', sku: 'KOPI-5', slug: 'kopi-lokal' }, quantity: 2, completed_at: '2026-11-20T00:00:00Z' }
const ownReview: CustomerReviewResponse['data']['reviews'][number] = { id: 4, order_item_id: 12, product: purchase.product, rating: 4, comment: 'Enak', is_visible: true, created_at: '2026-11-20T00:00:00Z', updated_at: '2026-11-20T00:00:00Z' }

describe('CustomerReviewsPage', () => {
  beforeEach(() => {
    vi.mocked(reviewService.eligible).mockResolvedValue(eligibleResponse([purchase]))
    vi.mocked(reviewService.mine).mockResolvedValue(mineResponse([ownReview]))
    vi.mocked(reviewService.create).mockResolvedValue({ success: true, data: { review: ownReview }, message: 'OK' } satisfies ReviewMutationResponse)
    vi.mocked(reviewService.update).mockResolvedValue({ success: true, data: { review: ownReview }, message: 'OK' } satisfies ReviewMutationResponse)
  })

  it('shows loading and then purchase-eligible items and own reviews', async () => {
    render(<MemoryRouter><CustomerReviewsPage /></MemoryRouter>)
    expect(screen.getByRole('status')).toHaveTextContent('Memuat ulasan')
    expect(await screen.findByText(/Pesanan ORD-6/)).toBeInTheDocument()
    expect(screen.getByText('Enak')).toBeInTheDocument()
    expect(screen.getByRole('link', { name: 'Lihat pesanan saya' })).toHaveAttribute('href', '/customer/orders')
  })

  it('creates a review from the eligible order item form', async () => {
    const user = userEvent.setup()
    render(<MemoryRouter><CustomerReviewsPage /></MemoryRouter>)
    const card = await screen.findByText(/Pesanan ORD-6/).then((node) => node.closest('article'))
    expect(card).not.toBeNull()
    await user.selectOptions(within(card as HTMLElement).getByLabelText('Rating'), '3')
    await user.type(within(card as HTMLElement).getByLabelText(/Komentar/), 'Mutunya baik')
    await user.click(within(card as HTMLElement).getByRole('button', { name: 'Simpan ulasan' }))
    await waitFor(() => expect(reviewService.create).toHaveBeenCalledWith(11, 3, 'Mutunya baik'))
    expect(await screen.findByRole('status')).toHaveTextContent('Ulasan berhasil dikirim')
  })

  it('edits only the customer visible review', async () => {
    const user = userEvent.setup()
    render(<MemoryRouter><CustomerReviewsPage /></MemoryRouter>)
    const card = await screen.findByText('Enak').then((node) => node.closest('article'))
    expect(card).not.toBeNull()
    await user.click(within(card as HTMLElement).getByRole('button', { name: 'Edit ulasan' }))
    await user.selectOptions(within(card as HTMLElement).getByLabelText('Rating'), '2')
    await user.clear(within(card as HTMLElement).getByLabelText(/Komentar/))
    await user.type(within(card as HTMLElement).getByLabelText(/Komentar/), 'Diperbarui')
    await user.click(within(card as HTMLElement).getByRole('button', { name: 'Simpan ulasan' }))
    await waitFor(() => expect(reviewService.update).toHaveBeenCalledWith(4, 2, 'Diperbarui'))
  })

  it('explains an empty state and does not offer edit for hidden reviews', async () => {
    vi.mocked(reviewService.eligible).mockResolvedValueOnce(eligibleResponse())
    vi.mocked(reviewService.mine).mockResolvedValueOnce(mineResponse([{ ...ownReview, is_visible: false }]))
    render(<MemoryRouter><CustomerReviewsPage /></MemoryRouter>)
    expect(await screen.findByText('Belum ada item pesanan yang dapat diulas.')).toBeInTheDocument()
    expect(screen.getByText('Ulasan ini disembunyikan oleh admin dan tidak dapat diedit.')).toBeInTheDocument()
    expect(screen.queryByRole('button', { name: 'Edit ulasan' })).not.toBeInTheDocument()
  })

  it('shows API errors and can retry loading after an unauthorized response', async () => {
    const user = userEvent.setup()
    vi.mocked(reviewService.eligible).mockRejectedValueOnce(new ApiError('Sesi berakhir. Silakan login kembali.', 401))
    render(<MemoryRouter><CustomerReviewsPage /></MemoryRouter>)
    expect(await screen.findByRole('alert')).toHaveTextContent('Sesi berakhir')
    expect(screen.queryByRole('button', { name: 'Edit ulasan' })).not.toBeInTheDocument()
    await user.click(screen.getByRole('button', { name: 'Coba lagi' }))
    expect(await screen.findByText('Enak')).toBeInTheDocument()
  })

  it('shows a failed submission without losing the eligible item', async () => {
    const user = userEvent.setup()
    vi.mocked(reviewService.create).mockRejectedValueOnce(new ApiError('Pesanan belum memenuhi syarat.', 422))
    render(<MemoryRouter><CustomerReviewsPage /></MemoryRouter>)
    const card = await screen.findByText(/Pesanan ORD-6/).then((node) => node.closest('article'))
    await user.click(within(card as HTMLElement).getByRole('button', { name: 'Simpan ulasan' }))
    expect(await screen.findByRole('alert')).toHaveTextContent('Pesanan belum memenuhi syarat')
    expect(screen.getByText(/Pesanan ORD-6/)).toBeInTheDocument()
    expect(reviewService.create).toHaveBeenCalledWith(11, 5, '')
  })
})
