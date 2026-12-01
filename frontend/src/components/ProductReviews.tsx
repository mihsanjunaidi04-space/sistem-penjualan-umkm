import { useEffect, useState } from 'react'
import { ApiError } from '../services/api'
import { reviewService } from '../services/reviewService'
import type { PublicReviewResponse } from '../types/review'

const ratingFormat = new Intl.NumberFormat('id-ID', { minimumFractionDigits: 2, maximumFractionDigits: 2 })

export function ProductReviews({ slug }: { slug: string }) {
  const [result, setResult] = useState<PublicReviewResponse['data'] | null>(null)
  const [page, setPage] = useState(1)
  const [reload, setReload] = useState(0)
  const [loading, setLoading] = useState(true)
  const [error, setError] = useState('')

  useEffect(() => {
    let active = true
    void reviewService.publicForProduct(slug, page)
      .then((response) => { if (active) setResult(response.data) })
      .catch((reason: unknown) => { if (active) setError(reason instanceof ApiError ? reason.message : 'Ulasan produk gagal dimuat.') })
      .finally(() => { if (active) setLoading(false) })
    return () => { active = false }
  }, [page, reload, slug])

  return <section className="panel-card review-section" aria-labelledby="product-reviews-heading">
    <div className="section-heading"><div><p className="eyebrow">Pengalaman pelanggan</p><h2 id="product-reviews-heading">Ulasan produk</h2></div>
      {result ? <p aria-label="Ringkasan rating">{ratingFormat.format(result.product.rating_average)} / 5 · {result.product.rating_count} ulasan</p> : null}
    </div>
    {loading ? <p role="status">Memuat ulasan...</p> : null}
    {error ? <p role="alert" className="form-error">{error}<button type="button" className="button-secondary" onClick={() => { setError(''); setLoading(true); setReload((current) => current + 1) }}>Coba lagi</button></p> : null}
    {!loading && !error && result?.reviews.length === 0 ? <p>Belum ada ulasan untuk produk ini.</p> : null}
    {!loading && !error ? <div className="review-list">{result?.reviews.map((review) => <article className="review-card" key={review.id}>
      <div><strong>{review.author_label}</strong><span aria-label={`Rating ${review.rating} dari 5`}>{'★'.repeat(review.rating)}{'☆'.repeat(5 - review.rating)}</span></div>
      {review.comment ? <p>{review.comment}</p> : <p className="review-muted">Tidak ada komentar.</p>}
      <time dateTime={review.created_at}>{new Date(review.created_at).toLocaleDateString('id-ID')}</time>
    </article>)}</div> : null}
    {result && result.pagination.total_pages > 1 ? <nav className="pagination" aria-label="Paginasi ulasan">
      <button type="button" className="pagination__button" disabled={page <= 1 || loading} onClick={() => { setLoading(true); setPage((current) => current - 1) }}>Sebelumnya</button>
      <span>Halaman {page} dari {result.pagination.total_pages}</span>
      <button type="button" className="pagination__button" disabled={page >= result.pagination.total_pages || loading} onClick={() => { setLoading(true); setPage((current) => current + 1) }}>Berikutnya</button>
    </nav> : null}
  </section>
}
