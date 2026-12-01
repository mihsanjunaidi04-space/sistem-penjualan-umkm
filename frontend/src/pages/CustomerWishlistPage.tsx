import { useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { ApiError } from '../services/api'
import { wishlistService } from '../services/wishlistService'
import type { WishlistItem } from '../types/wishlist'

const currency = new Intl.NumberFormat('id-ID', { style: 'currency', currency: 'IDR', maximumFractionDigits: 0 })

export function CustomerWishlistPage() {
  const [items, setItems] = useState<WishlistItem[]>([])
  const [loading, setLoading] = useState(true)
  const [error, setError] = useState('')
  const [removingId, setRemovingId] = useState<number | null>(null)
  const [requestVersion, setRequestVersion] = useState(0)

  useEffect(() => {
    let active = true
    void wishlistService.list()
      .then((response) => { if (active) setItems(response.data.items) })
      .catch((reason: unknown) => {
        if (!active) return
        setItems([])
        setError(reason instanceof ApiError && reason.status === 401
          ? 'Sesi berakhir. Silakan login kembali.'
          : reason instanceof Error ? reason.message : 'Wishlist gagal dimuat.')
      })
      .finally(() => { if (active) setLoading(false) })
    return () => { active = false }
  }, [requestVersion])

  const remove = async (itemId: number) => {
    setRemovingId(itemId)
    setError('')
    try {
      await wishlistService.remove(itemId)
      setItems((current) => current.filter((item) => item.id !== itemId))
    } catch (reason) {
      // A failed/ambiguous mutation may have completed on the server; hide the old view until reloaded.
      setItems([])
      setError(reason instanceof ApiError && reason.status === 401
        ? 'Sesi berakhir. Silakan login kembali.'
        : reason instanceof Error ? reason.message : 'Item wishlist gagal dihapus.')
    } finally {
      setRemovingId(null)
    }
  }

  return <section className="panel-card customer-wishlist">
    <div className="section-heading">
      <div><p className="eyebrow">Produk favorit</p><h2>Wishlist</h2><p>Harga dan stok mengikuti katalog saat ini. Wishlist tidak memesan stok atau menjamin ketersediaan produk.</p></div>
    </div>
    {loading ? <div className="state-card" role="status">Memuat wishlist...</div> : null}
    {error ? <div className="form-error" role="alert">{error}<button type="button" className="button-secondary wishlist-retry" onClick={() => { setItems([]); setError(''); setLoading(true); setRequestVersion((version) => version + 1) }}>Coba lagi</button></div> : null}
    {!loading && !error && items.length === 0 ? <div className="state-card"><h3>Wishlist masih kosong</h3><p>Simpan produk dari katalog untuk melihatnya di sini.</p><Link className="home-cta" to="/catalog">Lihat katalog</Link></div> : null}
    {!loading && !error && items.length > 0 ? <div className="wishlist-list">
      {items.map((item) => <article className="wishlist-item" key={item.id}>
        <div className="wishlist-item__image">
          {item.product.images[0] ? <img src={item.product.images[0].url} alt={item.product.images[0].alt_text ?? item.product.name} onError={(event) => { event.currentTarget.hidden = true }} /> : <span>Gambar tidak tersedia</span>}
        </div>
        <div className="wishlist-item__details">
          {item.product.is_active && item.product.category_active ? <Link to={`/products/${item.product.slug}`}><h3>{item.product.name}</h3></Link> : <h3>{item.product.name}</h3>}
          <p>SKU: {item.product.sku}</p>
          <p className="product-card__price">{currency.format(item.product.price)}</p>
          <p>{item.product.available_stock > 0 ? `Stok tersedia ${item.product.available_stock}` : 'Stok habis'}</p>
          {!item.available ? <span className="wishlist-unavailable">Tidak tersedia</span> : null}
        </div>
        <button type="button" className="button-secondary" disabled={removingId === item.id} onClick={() => void remove(item.id)}>
          {removingId === item.id ? 'Menghapus...' : 'Hapus dari wishlist'}
        </button>
      </article>)}
    </div> : null}
  </section>
}
