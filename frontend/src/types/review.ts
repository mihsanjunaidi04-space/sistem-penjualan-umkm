export interface ReviewProduct {
  id: number
  name: string
  sku: string
  slug?: string
}

export interface ReviewRecord {
  id: number
  order_item_id: number
  product: ReviewProduct
  rating: number
  comment: string | null
  is_visible: boolean
  created_at: string
  updated_at: string
}

export interface EligibleReviewItem {
  order_item_id: number
  order_id: number
  order_number: string
  product: ReviewProduct
  quantity: number
  completed_at: string | null
}

export interface ReviewPagination {
  page: number
  per_page: number
  total_count: number
  total_pages: number
}

export interface PublicReview {
  id: number
  rating: number
  comment: string | null
  created_at: string
  verified_purchase: boolean
  author_label: string
}

export interface PublicReviewResponse {
  success: boolean
  data: {
    product: { slug: string; rating_average: number; rating_count: number }
    reviews: PublicReview[]
    pagination: ReviewPagination
  }
  message: string
}

export interface CustomerReviewResponse {
  success: boolean
  data: { reviews: ReviewRecord[]; pagination: ReviewPagination }
  message: string
}

export interface EligibleReviewsResponse {
  success: boolean
  data: { items: EligibleReviewItem[]; pagination: ReviewPagination }
  message: string
}

export interface ReviewMutationResponse {
  success: boolean
  data: { review: ReviewRecord }
  message: string
}

export interface AdminReviewsResponse {
  success: boolean
  data: { reviews: ReviewRecord[]; pagination: ReviewPagination }
  message: string
}
