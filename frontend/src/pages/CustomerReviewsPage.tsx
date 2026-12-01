import { useEffect, useRef, useState } from 'react'
import { Link } from 'react-router-dom'
import { ApiError } from '../services/api'
import { reviewService } from '../services/reviewService'
import type { EligibleReviewItem, ReviewRecord } from '../types/review'

type ReviewDraft = { rating: number; comment: string }

export function CustomerReviewsPage() {
  const [eligible, setEligible] = useState<EligibleReviewItem[]>([])
  const [reviews, setReviews] = useState<ReviewRecord[]>([])
  const [loading, setLoading] = useState(true)
  const [savingId, setSavingId] = useState<number | null>(null)
  const [editingId, setEditingId] = useState<number | null>(null)
  const [drafts, setDrafts] = useState<Record<string, ReviewDraft>>({})
  const [error, setError] = useState('')
  const [message, setMessage] = useState('')
  const [reload, setReload] = useState(0)
  const requestSequence = useRef(0)

  useEffect(() => {
    const sequence = ++requestSequence.current
    void Promise.all([reviewService.eligible(), reviewService.mine()])
      .then(([eligibleResponse, reviewResponse]) => {
        if (sequence !== requestSequence.current) return
        setEligible(eligibleResponse.data.items)
        setReviews(reviewResponse.data.reviews)
        setDrafts((current) => {
          const next = { ...current }
          for (const item of eligibleResponse.data.items) next[`item-${item.order_item_id}`] ??= { rating: 5, comment: '' }
          for (const review of reviewResponse.data.reviews) next[`review-${review.id}`] ??= { rating: review.rating, comment: review.comment ?? '' }
          return next
        })
      })
      .catch((reason: unknown) => {
        if (sequence !== requestSequence.current) return
        setEligible([])
        setReviews([])
        setError(reason instanceof ApiError && reason.status === 401 ? 'Sesi berakhir. Silakan login kembali.' : reason instanceof Error ? reason.message : 'Ulasan gagal dimuat.')
      })
      .finally(() => { if (sequence === requestSequence.current) setLoading(false) })
    return () => { requestSequence.current += 1 }
  }, [reload])

  const setDraft = (key: string, change: Partial<ReviewDraft>) => setDrafts((current) => ({ ...current, [key]: { ...current[key], ...change } }))

  const submitNew = async (item: EligibleReviewItem) => {
    const key = `item-${item.order_item_id}`
    const draft = drafts[key] ?? { rating: 5, comment: '' }
    setSavingId(item.order_item_id)
    setError('')
    setMessage('')
    try {
      await reviewService.create(item.order_item_id, draft.rating, draft.comment)
      setMessage('Ulasan berhasil dikirim dan tampil untuk produk ini.')
      setLoading(true)
      setReload((current) => current + 1)
    } catch (reason) {
      setError(reason instanceof ApiError ? reason.message : 'Ulasan gagal dikirim.')
    } finally {
      setSavingId(null)
    }
  }

  const submitEdit = async (review: ReviewRecord) => {
    const key = `review-${review.id}`
    const draft = drafts[key] ?? { rating: review.rating, comment: review.comment ?? '' }
    setSavingId(review.id)
    setError('')
    setMessage('')
    try {
      await reviewService.update(review.id, draft.rating, draft.comment)
      setEditingId(null)
      setMessage('Perubahan ulasan berhasil disimpan.')
      setLoading(true)
      setReload((current) => current + 1)
    } catch (reason) {
      setError(reason instanceof ApiError ? reason.message : 'Perubahan ulasan gagal disimpan.')
    } finally {
      setSavingId(null)
    }
  }

  const form = (key: string, draft: ReviewDraft, onSave: () => void, busy: boolean) => <div className="review-form">
    <label>Rating
      <select value={draft.rating} onChange={(event) => setDraft(key, { rating: Number(event.target.value) })}>
        {[5, 4, 3, 2, 1].map((rating) => <option key={rating} value={rating}>{rating} dari 5</option>)}
      </select>
    </label>
    <label>Komentar (opsional)
      <textarea maxLength={2000} value={draft.comment} onChange={(event) => setDraft(key, { comment: event.target.value })} />
      <small>{draft.comment.length}/2000 karakter</small>
    </label>
    <button type="button" disabled={busy} onClick={onSave}>{busy ? 'Menyimpan...' : 'Simpan ulasan'}</button>
  </div>

  return <section className="customer-reviews">
    <div className="section-heading"><div><p className="eyebrow">Pesanan selesai</p><h2>Ulasan saya</h2><p>Ulasan hanya dapat dibuat untuk item pesanan yang telah selesai dan pembayarannya terverifikasi.</p></div></div>
    {error ? <div role="alert" className="form-error">{error}<button type="button" className="button-secondary" onClick={() => { setError(''); setLoading(true); setReload((current) => current + 1) }}>Coba lagi</button></div> : null}
    {message ? <p role="status" className="success-message">{message}</p> : null}
    {loading ? <div role="status" className="panel-card state-card">Memuat ulasan...</div> : null}
    {!loading && (!error || eligible.length > 0 || reviews.length > 0) ? <>
      <section className="panel-card review-section"><h3>Item yang dapat diulas</h3>
        {eligible.length === 0 ? <p>Belum ada item pesanan yang dapat diulas.</p> : <div className="review-list">{eligible.map((item) => {
          const key = `item-${item.order_item_id}`
          return <article className="review-card" key={item.order_item_id}>
            <h4>{item.product.name}</h4><p>SKU {item.product.sku} · Pesanan {item.order_number} · Jumlah {item.quantity}</p>
            {form(key, drafts[key] ?? { rating: 5, comment: '' }, () => void submitNew(item), savingId === item.order_item_id)}
          </article>
        })}</div>}
      </section>
      <section className="panel-card review-section"><h3>Ulasan yang pernah dikirim</h3>
        {reviews.length === 0 ? <p>Anda belum mengirim ulasan.</p> : <div className="review-list">{reviews.map((review) => {
          const key = `review-${review.id}`
          return <article className="review-card" key={review.id}>
            <h4>{review.product.name}</h4><p>SKU {review.product.sku} · Rating {review.rating} dari 5</p>
            {review.comment ? <p>{review.comment}</p> : <p className="review-muted">Tidak ada komentar.</p>}
            {review.is_visible ? editingId === review.id ? <>
              {form(key, drafts[key] ?? { rating: review.rating, comment: review.comment ?? '' }, () => void submitEdit(review), savingId === review.id)}
              <button type="button" className="button-secondary" disabled={savingId === review.id} onClick={() => setEditingId(null)}>Batal</button>
            </> : <button type="button" className="button-secondary" onClick={() => { setDraft(key, { rating: review.rating, comment: review.comment ?? '' }); setEditingId(review.id) }}>Edit ulasan</button>
              : <p className="review-muted">Ulasan ini disembunyikan oleh admin dan tidak dapat diedit.</p>}
          </article>
        })}</div>}
      </section>
      <Link to="/customer/orders">Lihat pesanan saya</Link>
    </> : null}
  </section>
}
