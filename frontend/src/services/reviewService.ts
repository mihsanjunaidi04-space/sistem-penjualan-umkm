import api from './api'
import type { AdminReviewsResponse, CustomerReviewResponse, EligibleReviewsResponse, PublicReviewResponse, ReviewMutationResponse } from '../types/review'

export const reviewService = {
  publicForProduct: async (slug: string, page = 1): Promise<PublicReviewResponse> => (await api.get(`/products/${encodeURIComponent(slug)}/reviews`, { params: { page, per_page: 10 } })) as unknown as PublicReviewResponse,
  eligible: async (): Promise<EligibleReviewsResponse> => (await api.get('/customer/reviews/eligible')) as unknown as EligibleReviewsResponse,
  mine: async (): Promise<CustomerReviewResponse> => (await api.get('/customer/reviews')) as unknown as CustomerReviewResponse,
  create: async (orderItemId: number, rating: number, comment: string): Promise<ReviewMutationResponse> => (await api.post(`/customer/order-items/${orderItemId}/review`, { rating, comment })) as unknown as ReviewMutationResponse,
  update: async (reviewId: number, rating: number, comment: string): Promise<ReviewMutationResponse> => (await api.patch(`/customer/reviews/${reviewId}`, { rating, comment })) as unknown as ReviewMutationResponse,
  adminList: async (page = 1, visibility?: 'visible' | 'hidden'): Promise<AdminReviewsResponse> => (await api.get('/admin/reviews', { params: { page, per_page: 20, visibility } })) as unknown as AdminReviewsResponse,
  moderate: async (reviewId: number, isVisible: boolean, reason: string): Promise<ReviewMutationResponse> => (await api.patch(`/admin/reviews/${reviewId}`, { is_visible: isVisible, reason })) as unknown as ReviewMutationResponse,
}
