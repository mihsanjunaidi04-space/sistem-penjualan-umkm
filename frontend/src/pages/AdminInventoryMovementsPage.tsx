import { useEffect, useState } from 'react'
import type { FormEvent } from 'react'
import { catalogService } from '../services/catalogService'
import { inventoryMovementService } from '../services/inventoryMovementService'
import type { Product } from '../types/catalog'
import type { InventoryMovement, InventoryMovementFilters, InventoryMovementType } from '../types/inventoryMovement'

const movementTypes: InventoryMovementType[] = ['stock_in', 'stock_out', 'reservation', 'reservation_release', 'reservation_conversion', 'adjustment', 'return']
const labels: Record<InventoryMovementType, string> = {
  stock_in: 'Stok fisik masuk',
  stock_out: 'Stok fisik keluar',
  reservation: 'Reservasi (bukan perubahan stok fisik)',
  reservation_release: 'Pelepasan reservasi (bukan perubahan stok fisik)',
  reservation_conversion: 'Konversi reservasi (perubahan stok saat approval)',
  adjustment: 'Penyesuaian',
  return: 'Retur',
}
const timeFormatter = new Intl.DateTimeFormat('id-ID', { dateStyle: 'medium', timeStyle: 'short', timeZone: 'Asia/Makassar' })

export function AdminInventoryMovementsPage() {
  const [products, setProducts] = useState<Product[]>([])
  const [movements, setMovements] = useState<InventoryMovement[]>([])
  const [pagination, setPagination] = useState({ page: 1, per_page: 20, total_count: 0, total_pages: 0 })
  const [draft, setDraft] = useState<Omit<InventoryMovementFilters, 'page' | 'per_page'>>({})
  const [filters, setFilters] = useState<Omit<InventoryMovementFilters, 'page' | 'per_page'>>({})
  const [page, setPage] = useState(1)
  const [loading, setLoading] = useState(true)
  const [error, setError] = useState('')

  useEffect(() => {
    let active = true
    catalogService.adminListProducts()
      .then((response) => { if (active) setProducts(response.data.products) })
      .catch((reason: unknown) => { if (active) setError(reason instanceof Error ? reason.message : 'Daftar produk gagal dimuat.') })
    return () => { active = false }
  }, [])

  useEffect(() => {
    let active = true
    inventoryMovementService.list({ ...filters, page, per_page: 20 })
      .then((response) => {
        if (!active) return
        setMovements(response.data.movements)
        setPagination(response.data.pagination)
      })
      .catch((reason: unknown) => { if (active) setError(reason instanceof Error ? reason.message : 'Riwayat stok gagal dimuat.') })
      .finally(() => { if (active) setLoading(false) })
    return () => { active = false }
  }, [filters, page])

  const applyFilters = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault()
    setLoading(true)
    setError('')
    setPage(1)
    setFilters({
      ...(draft.product_id ? { product_id: draft.product_id } : {}),
      ...(draft.movement_type ? { movement_type: draft.movement_type } : {}),
      ...(draft.from ? { from: draft.from } : {}),
      ...(draft.to ? { to: draft.to } : {}),
    })
  }

  const changePage = (nextPage: number) => {
    setLoading(true)
    setError('')
    setPage(nextPage)
  }

  return <section className="panel-card inventory-history">
    <div className="section-heading"><div><p className="eyebrow">Inventory</p><h2>Riwayat Stok</h2><p>Waktu ditampilkan dalam WITA. Reservation dan konversinya dibedakan dari stok fisik masuk/keluar.</p></div></div>
    <form className="inventory-filters" onSubmit={applyFilters}>
      <label>Produk<select value={draft.product_id ?? ''} onChange={(event) => setDraft((current) => ({ ...current, product_id: event.target.value ? Number(event.target.value) : undefined }))}><option value="">Semua produk</option>{products.map((product) => <option key={product.id} value={product.id}>{product.name} ({product.sku})</option>)}</select></label>
      <label>Tipe movement<select value={draft.movement_type ?? ''} onChange={(event) => setDraft((current) => ({ ...current, movement_type: (event.target.value || undefined) as InventoryMovementType | undefined }))}><option value="">Semua tipe</option>{movementTypes.map((type) => <option key={type} value={type}>{labels[type]}</option>)}</select></label>
      <label>Dari tanggal (WITA)<input type="date" value={draft.from ?? ''} onChange={(event) => setDraft((current) => ({ ...current, from: event.target.value || undefined }))} /></label>
      <label>Sampai tanggal (WITA)<input type="date" value={draft.to ?? ''} onChange={(event) => setDraft((current) => ({ ...current, to: event.target.value || undefined }))} /></label>
      <button type="submit">Terapkan filter</button>
    </form>
    {error ? <div className="form-error" role="alert">{error}</div> : null}
    {loading ? <div className="state-card">Memuat riwayat stok...</div> : null}
    {!loading && !error && movements.length === 0 ? <div className="state-card">Tidak ada pergerakan stok untuk filter ini.</div> : null}
    {!loading && !error && movements.length > 0 ? <>
      <div className="table-scroll"><table className="inventory-movement-table"><thead><tr><th>Waktu (WITA)</th><th>Produk</th><th>Tipe</th><th>Quantity / delta</th><th>Sebelum</th><th>Sesudah</th><th>Alasan / referensi</th><th>Admin</th></tr></thead><tbody>
        {movements.map((movement) => <MovementRow key={movement.id} movement={movement} />)}
      </tbody></table></div>
      <div className="pagination" aria-label="Halaman riwayat stok">
        <button className="pagination__button" type="button" disabled={page <= 1 || loading} onClick={() => changePage(page - 1)}>Sebelumnya</button>
        <span>Halaman {pagination.page} dari {pagination.total_pages} · {pagination.total_count} movement</span>
        <button className="pagination__button" type="button" disabled={page >= pagination.total_pages || loading} onClick={() => changePage(page + 1)}>Berikutnya</button>
      </div>
    </> : null}
  </section>
}

function MovementRow({ movement }: { movement: InventoryMovement }) {
  return <tr>
    <td>{timeFormatter.format(new Date(movement.created_at))}</td>
    <td>{movement.product.name}<small>{movement.product.sku} · #{movement.product.id}</small></td>
    <td>{labels[movement.movement_type]}</td>
    <td>{movement.quantity > 0 ? '+' : ''}{movement.quantity}</td>
    <td>{movement.stock_before}</td>
    <td>{movement.stock_after}</td>
    <td>{movement.notes || '—'}{movement.reference ? <small>Ref: {movement.reference}</small> : null}</td>
    <td>{movement.created_by?.name ?? 'Tidak tercatat'}</td>
  </tr>
}
