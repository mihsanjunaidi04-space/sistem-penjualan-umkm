import api from './api'
import type { InventoryMovementFilters, InventoryMovementListResponse } from '../types/inventoryMovement'

export const inventoryMovementService = {
  list: async (filters: InventoryMovementFilters): Promise<InventoryMovementListResponse> =>
    (await api.get('/admin/inventory-movements', { params: filters })) as unknown as InventoryMovementListResponse,
}
