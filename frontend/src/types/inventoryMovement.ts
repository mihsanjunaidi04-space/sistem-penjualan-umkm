export type InventoryMovementType = 'stock_in' | 'stock_out' | 'reservation' | 'reservation_release' | 'reservation_conversion' | 'adjustment' | 'return'

export interface InventoryMovement {
  id: number
  product: { id: number; name: string; sku: string }
  movement_type: InventoryMovementType
  quantity: number
  stock_before: number
  stock_after: number
  notes: string | null
  reference: string | null
  created_by: { id: number; name: string } | null
  created_at: string
}

export interface InventoryMovementFilters {
  page?: number
  per_page?: number
  product_id?: number
  movement_type?: InventoryMovementType
  from?: string
  to?: string
}

export interface InventoryMovementListResponse {
  success: boolean
  data: {
    movements: InventoryMovement[]
    pagination: { page: number; per_page: number; total_count: number; total_pages: number }
  }
  message: string
}
