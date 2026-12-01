import { render, screen, waitFor, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { MemoryRouter } from 'react-router-dom'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { AdminReviewsPage } from './AdminReviewsPage'
import { reviewService } from '../services/reviewService'
import type { AdminReviewsResponse, ReviewMutationResponse } from '../types/review'

vi.mock('../services/reviewService', () => ({ reviewService: { adminList: vi.fn(), moderate: vi.fn() } }))

const entry: AdminReviewsResponse['data']['reviews'][number] = { id: 9, order_item_id: 3, product: { id: 4, name: 'Madu', sku: 'MAD-4' }, rating: 1, comment: 'Teks review', is_visible: true, created_at: '2026-11-21T00:00:00Z', updated_at: '2026-11-21T00:00:00Z' }
const result = (reviews = [entry]): AdminReviewsResponse => ({ success: true, data: { reviews, pagination: { page: 1, per_page: 20, total_count: reviews.length, total_pages: reviews.length ? 1 : 0 } }, message: 'OK' })

describe('AdminReviewsPage', () => {
  beforeEach(() => {
    vi.mocked(reviewService.adminList).mockResolvedValue(result())
    vi.mocked(reviewService.moderate).mockResolvedValue({ success: true, data: { review: entry }, message: 'OK' } satisfies ReviewMutationResponse)
  })

  it('requires a moderation reason before changing visibility', async () => {
    const user = userEvent.setup()
    render(<MemoryRouter><AdminReviewsPage /></MemoryRouter>)
    const card = await screen.findByRole('heading', { name: 'Madu' }).then((node) => node.closest('article'))
    expect(card).not.toBeNull()
    expect(within(card as HTMLElement).queryByText(/@/)).not.toBeInTheDocument()
    await user.click(within(card as HTMLElement).getByRole('button', { name: 'Sembunyikan ulasan' }))
    expect(screen.getByRole('alert')).toHaveTextContent('Alasan moderasi wajib diisi')
    expect(reviewService.moderate).not.toHaveBeenCalled()
  })

  it('sends only visibility and reason for moderation', async () => {
    const user = userEvent.setup()
    render(<MemoryRouter><AdminReviewsPage /></MemoryRouter>)
    const card = await screen.findByRole('heading', { name: 'Madu' }).then((node) => node.closest('article'))
    expect(card).not.toBeNull()
    await user.type(within(card as HTMLElement).getByLabelText('Alasan moderasi'), 'Melanggar kebijakan')
    await user.click(within(card as HTMLElement).getByRole('button', { name: 'Sembunyikan ulasan' }))
    await waitFor(() => expect(reviewService.moderate).toHaveBeenCalledWith(9, false, 'Melanggar kebijakan'))
  })

  it('loads hidden moderation rows when the admin selects that filter', async () => {
    const user = userEvent.setup()
    render(<MemoryRouter><AdminReviewsPage /></MemoryRouter>)
    await screen.findByRole('heading', { name: 'Madu' })
    await user.selectOptions(screen.getByLabelText('Status visibilitas'), 'hidden')
    await waitFor(() => expect(reviewService.adminList).toHaveBeenLastCalledWith(1, 'hidden'))
  })
})
