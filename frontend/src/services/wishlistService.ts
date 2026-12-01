import api from './api'
import type { WishlistItemResponse, WishlistResponse } from '../types/wishlist'

export const wishlistService = {
  list: async (): Promise<WishlistResponse> => (await api.get('/customer/wishlist')) as unknown as WishlistResponse,
  add: async (productId: number): Promise<WishlistItemResponse> => (await api.post('/customer/wishlist/items', { product_id: productId })) as unknown as WishlistItemResponse,
  remove: async (itemId: number): Promise<void> => { await api.delete(`/customer/wishlist/items/${itemId}`) },
}
