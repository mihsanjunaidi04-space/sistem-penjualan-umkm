import { useEffect, useRef, useState } from 'react'
import type { ChangeEvent, FormEvent } from 'react'
import { catalogService } from '../services/catalogService'
import type { Category, CategoryPayload, Product, ProductPayload, ProductUpdatePayload } from '../types/catalog'
import { ApiError } from '../services/api'

const emptyCategory: CategoryPayload = { name: '', description: '', is_active: true }
const emptyProduct: ProductPayload = { category_id: 0, name: '', sku: '', description: '', price: 0, stock_on_hand: 0, is_active: true }

interface PendingImageUpload {
  productId: number
  productName: string
}

export function AdminCatalogPage() {
  const [categories, setCategories] = useState<Category[]>([])
  const [products, setProducts] = useState<Product[]>([])
  const [categoryForm, setCategoryForm] = useState<CategoryPayload>(emptyCategory)
  const [productForm, setProductForm] = useState<ProductPayload>(emptyProduct)
  const [editingCategory, setEditingCategory] = useState<number | null>(null)
  const [editingProduct, setEditingProduct] = useState<number | null>(null)
  const [expectedStockOnHand, setExpectedStockOnHand] = useState<number | null>(null)
  const [stockChangeReason, setStockChangeReason] = useState('')
  const [stockConflict, setStockConflict] = useState(false)
  const [selectedImage, setSelectedImage] = useState<File | null>(null)
  const [pendingImageUpload, setPendingImageUpload] = useState<PendingImageUpload | null>(null)
  const [submittingCategory, setSubmittingCategory] = useState(false)
  const [submittingProduct, setSubmittingProduct] = useState(false)
  const [deletingImageId, setDeletingImageId] = useState<number | null>(null)
  const [reloadingConflict, setReloadingConflict] = useState(false)
  const [message, setMessage] = useState('')
  const [error, setError] = useState('')
  const [loading, setLoading] = useState(true)
  const categorySubmitLock = useRef(false)
  const productSubmitLock = useRef(false)
  const deleteImageLock = useRef(false)
  const reloadConflictLock = useRef(false)

  const load = async () => {
    setLoading(true)
    try {
      const [categoryResponse, productResponse] = await Promise.all([catalogService.adminListCategories(), catalogService.adminListProducts()])
      setCategories(categoryResponse.data.categories); setProducts(productResponse.data.products)
      setProductForm((current) => current.category_id ? current : { ...emptyProduct, category_id: categoryResponse.data.categories[0]?.id ?? 0 })
    } catch (reason) { setError(reason instanceof Error ? reason.message : 'Data katalog gagal dimuat.') } finally { setLoading(false) }
  }

  useEffect(() => { void load() }, [])

  const resetProductForm = () => {
    setProductForm({ ...emptyProduct, category_id: categories[0]?.id ?? 0 })
    setSelectedImage(null)
    setPendingImageUpload(null)
    setEditingProduct(null)
    setExpectedStockOnHand(null)
    setStockChangeReason('')
    setStockConflict(false)
  }

  const submitCategory = async (event: FormEvent) => {
    event.preventDefault()
    if (categorySubmitLock.current) return
    categorySubmitLock.current = true
    setSubmittingCategory(true)
    setError(''); setMessage('')
    try {
      if (editingCategory) await catalogService.updateCategory(editingCategory, categoryForm)
      else await catalogService.createCategory(categoryForm)
      setCategoryForm(emptyCategory); setEditingCategory(null); setMessage('Kategori berhasil disimpan.'); await load()
    } catch (reason) {
      setError(reason instanceof Error ? reason.message : 'Kategori gagal disimpan.')
    } finally {
      categorySubmitLock.current = false
      setSubmittingCategory(false)
    }
  }

  const submitProduct = async (event: FormEvent) => {
    event.preventDefault()
    if (productSubmitLock.current) return
    productSubmitLock.current = true
    setSubmittingProduct(true)
    setError(''); setMessage('')
    const stockChanged = editingProduct !== null && expectedStockOnHand !== null && productForm.stock_on_hand !== expectedStockOnHand
    try {
      const updatePayload: ProductUpdatePayload = { ...productForm }
      if (stockChanged) {
        updatePayload.expected_stock_on_hand = expectedStockOnHand as number
        updatePayload.stock_change_reason = stockChangeReason
      } else {
        delete updatePayload.stock_on_hand
      }
      const response = editingProduct
        ? await catalogService.updateProduct(editingProduct, updatePayload)
        : await catalogService.createProduct(productForm)
      const savedProduct = response.data.product

      if (selectedImage) {
        try {
          await catalogService.uploadImage(savedProduct.id, selectedImage, savedProduct.name)
        } catch (uploadReason) {
          setEditingProduct(savedProduct.id)
          setExpectedStockOnHand(savedProduct.stock_on_hand)
          setStockChangeReason('')
          setStockConflict(false)
          setPendingImageUpload({ productId: savedProduct.id, productName: savedProduct.name })
          setMessage('Produk berhasil disimpan, tetapi unggah gambar gagal.')
          setError(uploadReason instanceof Error ? uploadReason.message : 'Unggah gambar gagal. Coba unggah ulang tanpa membuat produk baru.')
          try { await load() } catch { /* preserve partial upload state */ }
          return
        }
      }

      resetProductForm()
      setMessage('Produk berhasil disimpan.')
      await load()
    } catch (reason) {
      if (reason instanceof ApiError && reason.code === 'STOCK_UPDATE_CONFLICT') {
        setStockConflict(true)
        setError('Stok produk sudah berubah sejak form dibuka. Muat ulang data produk sebelum menyimpan perubahan stok.')
      } else setError(reason instanceof Error ? reason.message : 'Produk gagal disimpan.')
    } finally {
      productSubmitLock.current = false
      setSubmittingProduct(false)
    }
  }

  const retryImageUpload = async () => {
    if (!pendingImageUpload || !selectedImage || productSubmitLock.current) return
    productSubmitLock.current = true
    setSubmittingProduct(true)
    setError('')
    try {
      await catalogService.uploadImage(pendingImageUpload.productId, selectedImage, pendingImageUpload.productName)
      resetProductForm()
      setMessage('Gambar produk berhasil diunggah.')
      await load()
    } catch (reason) {
      setMessage('Produk berhasil disimpan, tetapi unggah gambar gagal.')
      setError(reason instanceof Error ? reason.message : 'Unggah gambar gagal. Silakan coba lagi.')
    } finally {
      productSubmitLock.current = false
      setSubmittingProduct(false)
    }
  }

  const editCategory = (category: Category) => { setEditingCategory(category.id); setCategoryForm({ name: category.name, description: category.description ?? '', is_active: category.is_active }) }
  const editProduct = (product: Product) => { setEditingProduct(product.id); setExpectedStockOnHand(product.stock_on_hand); setStockChangeReason(''); setStockConflict(false); setPendingImageUpload(null); setProductForm({ category_id: product.category.id, name: product.name, slug: product.slug, sku: product.sku, description: product.description ?? '', price: product.price, stock_on_hand: product.stock_on_hand, is_active: product.is_active }) }
  const setNumber = (field: 'price' | 'stock_on_hand', event: ChangeEvent<HTMLInputElement>) => setProductForm((current) => ({ ...current, [field]: Number(event.target.value) }))
  const cancelCategory = () => { setEditingCategory(null); setCategoryForm(emptyCategory) }
  const cancelProduct = () => { resetProductForm() }
  const reloadConflictedProduct = async () => {
    if (!editingProduct || reloadConflictLock.current) return
    reloadConflictLock.current = true
    setReloadingConflict(true)
    setLoading(true)
    try {
      const response = await catalogService.adminListProducts()
      setProducts(response.data.products)
      const latest = response.data.products.find((item) => item.id === editingProduct)
      if (latest) {
        editProduct(latest)
        setError('Data terbaru dimuat. Periksa kembali perubahan sebelum menyimpan.')
      } else setError('Produk tidak ditemukan pada data terbaru.')
    } catch (reason) { setError(reason instanceof Error ? reason.message : 'Data produk terbaru gagal dimuat.') } finally { reloadConflictLock.current = false; setReloadingConflict(false); setLoading(false) }
  }
  const removeImage = async (productId: number, imageId: number) => {
    if (deleteImageLock.current) return
    deleteImageLock.current = true
    setDeletingImageId(imageId)
    setError('')
    try { await catalogService.deleteImage(productId, imageId); setMessage('Gambar berhasil dihapus.'); await load() } catch (reason) { setError(reason instanceof Error ? reason.message : 'Gambar gagal dihapus.') } finally { deleteImageLock.current = false; setDeletingImageId(null) }
  }

  const stockChanged = editingProduct !== null && expectedStockOnHand !== null && productForm.stock_on_hand !== expectedStockOnHand

  return <div className="catalog-admin">{message ? <div className="success-message">{message}</div> : null}{error ? <div className="form-error" role="alert">{error}{stockConflict ? <button type="button" className="button-link" disabled={reloadingConflict} onClick={() => void reloadConflictedProduct()}>{reloadingConflict ? 'Memuat ulang...' : 'Muat ulang data produk'}</button> : null}{pendingImageUpload && selectedImage ? <button type="button" className="button-link" disabled={submittingProduct} onClick={() => void retryImageUpload()}>{submittingProduct ? 'Mengunggah...' : 'Coba unggah gambar lagi'}</button> : null}</div> : null}{loading ? <div className="panel-card state-card">Memuat data katalog...</div> : null}<div className="admin-catalog-grid">
    <section className="panel-card"><div className="section-heading"><div><p className="eyebrow">Kategori</p><h2>{editingCategory ? 'Edit kategori' : 'Tambah kategori'}</h2></div></div><form className="catalog-form" onSubmit={(event) => void submitCategory(event)}><label>Nama<input required maxLength={150} value={categoryForm.name} onChange={(event) => setCategoryForm({ ...categoryForm, name: event.target.value })} /></label><label>Deskripsi<textarea maxLength={2000} value={categoryForm.description} onChange={(event) => setCategoryForm({ ...categoryForm, description: event.target.value })} /></label><label className="checkbox-field"><input type="checkbox" checked={categoryForm.is_active} onChange={(event) => setCategoryForm({ ...categoryForm, is_active: event.target.checked })} /> Aktif</label><div className="form-actions"><button type="submit" disabled={submittingCategory}>{submittingCategory ? 'Menyimpan...' : 'Simpan'}</button>{editingCategory ? <button type="button" className="button-secondary" disabled={submittingCategory} onClick={cancelCategory}>Batal</button> : null}</div></form><div className="admin-list">{categories.map((category) => <div className="admin-list__row" key={category.id}><div><strong>{category.name}</strong><small>{category.products_count ?? 0} produk · {category.is_active ? 'Aktif' : 'Nonaktif'}</small></div><button type="button" className="button-link" onClick={() => editCategory(category)}>Edit</button></div>)}</div></section>
    <section className="panel-card"><div className="section-heading"><div><p className="eyebrow">Produk</p><h2>{editingProduct ? 'Edit produk' : 'Tambah produk'}</h2></div></div><form className="catalog-form" onSubmit={(event) => void submitProduct(event)}><label>Nama<input required maxLength={180} value={productForm.name} onChange={(event) => setProductForm({ ...productForm, name: event.target.value })} /></label><label>SKU<input required maxLength={120} value={productForm.sku} onChange={(event) => setProductForm({ ...productForm, sku: event.target.value })} /></label><label>Kategori<select required value={productForm.category_id} onChange={(event) => setProductForm({ ...productForm, category_id: Number(event.target.value) })}>{categories.map((category) => <option key={category.id} value={category.id}>{category.name}</option>)}</select></label><div className="form-row"><label>Harga<input required min="0" type="number" value={productForm.price} onChange={(event) => setNumber('price', event)} /></label><label>Stok fisik<input required min="0" type="number" value={productForm.stock_on_hand} onChange={(event) => setNumber('stock_on_hand', event)} /></label></div>{stockChanged ? <label>Alasan perubahan stok<textarea required value={stockChangeReason} onChange={(event) => setStockChangeReason(event.target.value)} /></label> : null}<p className="summary-note">Stok tersedia dihitung dari stok fisik dikurangi stok yang direservasi.</p><label>Deskripsi<textarea maxLength={5000} value={productForm.description} onChange={(event) => setProductForm({ ...productForm, description: event.target.value })} /></label><label>Gambar<input type="file" accept="image/jpeg,image/png,image/webp" onChange={(event) => setSelectedImage(event.target.files?.[0] ?? null)} /></label><label className="checkbox-field"><input type="checkbox" checked={productForm.is_active} onChange={(event) => setProductForm({ ...productForm, is_active: event.target.checked })} /> Aktif</label><div className="form-actions"><button type="submit" disabled={submittingProduct}>{submittingProduct ? 'Menyimpan...' : 'Simpan'}</button>{editingProduct ? <button type="button" className="button-secondary" disabled={submittingProduct} onClick={cancelProduct}>Batal</button> : null}</div></form><div className="admin-list">{products.map((product) => <div className="admin-list__row" key={product.id}><div><strong>{product.name}</strong><small>{product.category.name} · {product.is_active ? `Stok tersedia ${product.available_stock} · fisik ${product.stock_on_hand} · reservasi ${product.reserved_stock}` : 'Nonaktif'}</small>{product.images.length ? <div className="image-admin-list">{product.images.map((image) => <span key={image.id}><img src={image.url} alt={image.alt_text ?? product.name} /><button type="button" className="button-link" disabled={deletingImageId !== null} onClick={() => void removeImage(product.id, image.id)}>{deletingImageId === image.id ? 'Menghapus...' : 'Hapus gambar'}</button></span>)}</div> : null}</div><button type="button" className="button-link" onClick={() => editProduct(product)}>Edit</button></div>)}</div></section>
  </div></div>
}
