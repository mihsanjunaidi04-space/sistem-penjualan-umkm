export interface WishlistProduct {
  id: number
  name: string
  slug: string
  sku: string
  description: string | null
  price: number
  stock_on_hand: number
  reserved_stock: number
  available_stock: number
  is_active: boolean
  category_active: boolean
  images: Array<{ id: number; alt_text: string | null; position: number; url: string }>
}

export interface WishlistItem {
  id: number
  created_at: string
  available: boolean
  product: WishlistProduct
}

export interface WishlistResponse {
  success: boolean
  data: { items: WishlistItem[] }
  message: string
}

export interface WishlistItemResponse {
  success: boolean
  data: { item: WishlistItem }
  message: string
}
