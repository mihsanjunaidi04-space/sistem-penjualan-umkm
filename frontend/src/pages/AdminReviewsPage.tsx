import { useEffect, useState } from 'react'
import { ApiError } from '../services/api'
import { reviewService } from '../services/reviewService'
import type { ReviewRecord } from '../types/review'

export function AdminReviewsPage() {
  const [reviews, setReviews] = useState<ReviewRecord[]>([])
  const [visibility, setVisibility] = useState<'all' | 'visible' | 'hidden'>('all')
  const [page, setPage] = useState(1)
  const [totalPages, setTotalPages] = useState(0)
  const [reasons, setReasons] = useState<Record<number, string>>({})
  const [loading, setLoading] = useState(true)
  const [busyId, setBusyId] = useState<number | null>(null)
  const [error, setError] = useState('')
  const [message, setMessage] = useState('')
  const [reload, setReload] = useState(0)

  useEffect(() => {
    let active = true
    void reviewService.adminList(page, visibility === 'all' ? undefined : visibility)
      .then((response) => { if (active) { setReviews(response.data.reviews); setTotalPages(response.data.pagination.total_pages) } })
      .catch((reason: unknown) => { if (active) { setReviews([]); setError(reason instanceof ApiError ? reason.message : 'Daftar ulasan gagal dimuat.') } })
      .finally(() => { if (active) setLoading(false) })
    return () => { active = false }
  }, [page, reload, visibility])

  const moderate = async (review: ReviewRecord) => {
    const reason = reasons[review.id]?.trim() ?? ''
    if (!reason) { setError('Alasan moderasi wajib diisi.'); return }
    setBusyId(review.id)
    setError('')
    setMessage('')
    try {
      await reviewService.moderate(review.id, !review.is_visible, reason)
      setMessage(review.is_visible ? 'Ulasan berhasil disembunyikan.' : 'Ulasan berhasil ditampilkan kembali.')
      setReasons((current) => ({ ...current, [review.id]: '' }))
      setReload((current) => current + 1)
    } catch (reasonError) {
      setError(reasonError instanceof ApiError ? reasonError.message : 'Moderasi ulasan gagal disimpan.')
    } finally {
      setBusyId(null)
    }
  }

  return <section className="admin-reviews">
    <div className="section-heading"><div><p className="eyebrow">Moderasi konten</p><h2>Ulasan produk</h2><p>Alasan wajib dicatat untuk setiap perubahan visibilitas.</p></div></div>
    <label className="search-field">Status visibilitas
      <select value={visibility} onChange={(event) => { setLoading(true); setError(''); setPage(1); setVisibility(event.target.value as typeof visibility) }}>
        <option value="all">Semua</option><option value="visible">Ditampilkan</option><option value="hidden">Disembunyikan</option>
      </select>
    </label>
    {error ? <div role="alert" className="form-error">{error}<button type="button" className="button-secondary" onClick={() => { setError(''); setLoading(true); setReload((current) => current + 1) }}>Coba lagi</button></div> : null}
    {message ? <p role="status" className="success-message">{message}</p> : null}
    {loading ? <div role="status" className="panel-card state-card">Memuat ulasan...</div> : null}
    {!loading && !error && reviews.length === 0 ? <div className="panel-card state-card">Tidak ada ulasan pada filter ini.</div> : null}
    {!loading && (!error || reviews.length > 0) ? <div className="review-list">{reviews.map((review) => <article className="panel-card review-card" key={review.id}>
      <div><h3>{review.product.name}</h3><p>SKU {review.product.sku} · Rating {review.rating} dari 5</p></div>
      {review.comment ? <p>{review.comment}</p> : <p className="review-muted">Tidak ada komentar.</p>}
      <p>Status: {review.is_visible ? 'Ditampilkan' : 'Disembunyikan'}</p>
      <label>Alasan moderasi<textarea maxLength={2000} value={reasons[review.id] ?? ''} onChange={(event) => setReasons((current) => ({ ...current, [review.id]: event.target.value }))} /></label>
      <button type="button" disabled={busyId === review.id} onClick={() => void moderate(review)}>{busyId === review.id ? 'Menyimpan...' : review.is_visible ? 'Sembunyikan ulasan' : 'Tampilkan kembali'}</button>
    </article>)}</div> : null}
    {totalPages > 1 ? <nav className="pagination" aria-label="Paginasi ulasan admin"><button type="button" disabled={page <= 1 || loading} onClick={() => { setLoading(true); setPage((current) => current - 1) }}>Sebelumnya</button><span>Halaman {page} dari {totalPages}</span><button type="button" disabled={page >= totalPages || loading} onClick={() => { setLoading(true); setPage((current) => current + 1) }}>Berikutnya</button></nav> : null}
  </section>
}
