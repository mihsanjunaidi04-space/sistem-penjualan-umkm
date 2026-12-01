import { useState } from 'react'
import { Link } from 'react-router-dom'
import { useAuth } from '../app/AuthProvider'
import { wishlistService } from '../services/wishlistService'
import type { Product } from '../types/catalog'

export function WishlistAddButton({ product }: { product: Product }) {
  const { user } = useAuth()
  const [pending, setPending] = useState(false)
  const [message, setMessage] = useState('')
  const [error, setError] = useState('')

  if (user?.role !== 'customer') {
    return user ? null : <Link className="button-secondary wishlist-login-link" to="/login">Login untuk simpan</Link>
  }

  const add = async () => {
    setPending(true)
    setMessage('')
    setError('')
    try {
      const response = await wishlistService.add(product.id)
      setMessage(response.message)
    } catch (reason) {
      setError(reason instanceof Error ? reason.message : 'Produk gagal ditambahkan ke wishlist.')
    } finally {
      setPending(false)
    }
  }

  return <div className="wishlist-add-action">
    <button className="button-secondary" type="button" disabled={pending} onClick={() => void add()}>
      {pending ? 'Menyimpan...' : 'Simpan ke wishlist'}
    </button>
    {message ? <span role="status">{message}</span> : null}
    {error ? <span className="form-error" role="alert">{error}</span> : null}
  </div>
}
