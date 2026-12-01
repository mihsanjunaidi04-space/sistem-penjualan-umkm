import { render, screen, waitFor, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { AdminCatalogPage } from './AdminCatalogPage'
import { ApiError } from '../services/api'
import { catalogService } from '../services/catalogService'
import type { Category, Product } from '../types/catalog'

vi.mock('../services/catalogService', () => ({
  catalogService: {
    adminListCategories: vi.fn(),
    adminListProducts: vi.fn(),
    createCategory: vi.fn(),
    updateCategory: vi.fn(),
    createProduct: vi.fn(),
    updateProduct: vi.fn(),
    uploadImage: vi.fn(),
    deleteImage: vi.fn(),
  },
}))

const category: Category = { id: 4, name: 'Minuman', slug: 'minuman', description: null, is_active: true }

const product = (stockOnHand = 10): Product => ({
  id: 12,
  name: 'Kopi Lokal',
  slug: 'kopi-lokal',
  sku: 'KOPI-12',
  description: 'Arabika',
  price: 25000,
  stock_on_hand: stockOnHand,
  reserved_stock: 2,
  available_stock: stockOnHand - 2,
  is_active: true,
  category: { id: category.id, name: category.name, slug: category.slug },
  images: [],
})

const listResponse = (products: Product[]) => ({ data: { products, pagination: { page: 1, per_page: 20, total: products.length, total_pages: 1 } } })
const categoriesResponse = { data: { categories: [category] } }
const productResponse = { data: { product: product() } }

function productSection() {
  return screen.getByRole('heading', { name: /produk/i }).closest('section') as HTMLElement
}

async function openProductForEdit(user: ReturnType<typeof userEvent.setup>) {
  await screen.findByText('Kopi Lokal')
  const section = productSection()
  await user.click(within(section).getByRole('button', { name: 'Edit' }))
  return section
}

describe('AdminCatalogPage stock behavior', () => {
  beforeEach(() => {
    vi.mocked(catalogService.adminListCategories).mockResolvedValue(categoriesResponse as never)
    vi.mocked(catalogService.adminListProducts).mockResolvedValue(listResponse([product()]) as never)
    vi.mocked(catalogService.createProduct).mockResolvedValue(productResponse as never)
    vi.mocked(catalogService.updateProduct).mockResolvedValue(productResponse as never)
    vi.mocked(catalogService.uploadImage).mockResolvedValue(undefined)
    vi.mocked(catalogService.deleteImage).mockResolvedValue(undefined)
  })

  it('sends the stock baseline seen when editing, the new quantity, and the entered reason', async () => {
    const user = userEvent.setup()
    render(<AdminCatalogPage />)
    const section = await openProductForEdit(user)

    expect(within(section).getByLabelText('Stok fisik')).toHaveValue(10)
    await user.clear(within(section).getByLabelText('Stok fisik'))
    await user.type(within(section).getByLabelText('Stok fisik'), '14')
    await user.type(within(section).getByLabelText('Alasan perubahan stok'), '  Stok opname  ')
    await user.click(within(section).getByRole('button', { name: 'Simpan' }))

    await waitFor(() => expect(catalogService.updateProduct).toHaveBeenCalledTimes(1))
    expect(catalogService.updateProduct).toHaveBeenCalledWith(12, expect.objectContaining({
      stock_on_hand: 14,
      expected_stock_on_hand: 10,
      stock_change_reason: '  Stok opname  ',
    }))
    expect(catalogService.updateProduct).toHaveBeenCalledWith(12, expect.not.objectContaining({ reserved_stock: expect.anything() }))
  })

  it('updates non-stock product fields without asking for a stock reason or sending stock fields', async () => {
    const user = userEvent.setup()
    render(<AdminCatalogPage />)
    const section = await openProductForEdit(user)

    await user.clear(within(section).getByLabelText('Nama'))
    await user.type(within(section).getByLabelText('Nama'), 'Kopi Pilihan')
    expect(within(section).queryByLabelText('Alasan perubahan stok')).not.toBeInTheDocument()
    await user.click(within(section).getByRole('button', { name: 'Simpan' }))

    await waitFor(() => expect(catalogService.updateProduct).toHaveBeenCalledTimes(1))
    const payload = vi.mocked(catalogService.updateProduct).mock.calls[0][1]
    expect(payload).toMatchObject({ name: 'Kopi Pilihan' })
    expect(payload).not.toHaveProperty('stock_on_hand')
    expect(payload).not.toHaveProperty('expected_stock_on_hand')
    expect(payload).not.toHaveProperty('stock_change_reason')
  })

  it('blocks a stock change without a reason through the required-field validation', async () => {
    const user = userEvent.setup()
    render(<AdminCatalogPage />)
    const section = await openProductForEdit(user)
    const stockInput = within(section).getByLabelText('Stok fisik')
    expect(stockInput).toHaveValue(10)

    await user.clear(stockInput)
    await user.type(stockInput, '14')
    const reasonInput = within(section).getByLabelText('Alasan perubahan stok')
    expect(reasonInput).toBeRequired()
    expect(reasonInput).toHaveValue('')
    await user.click(within(section).getByRole('button', { name: 'Simpan' }))

    expect(reasonInput).toBeInvalid()
    expect(reasonInput).toHaveAccessibleName('Alasan perubahan stok')
    expect(reasonInput).toHaveProperty('validationMessage')
    expect((reasonInput as HTMLTextAreaElement).validationMessage).not.toBe('')
    expect(within(section).getByLabelText('Stok fisik')).toHaveValue(14)
    expect(catalogService.updateProduct).not.toHaveBeenCalled()
  })

  it('shows a stale-stock conflict without retrying, then reloads the latest baseline for a deliberate new update', async () => {
    const user = userEvent.setup()
    vi.mocked(catalogService.adminListProducts)
      .mockResolvedValueOnce(listResponse([product(10)]) as never)
      .mockResolvedValueOnce(listResponse([product(12)]) as never)
      .mockResolvedValue(listResponse([product(15)]) as never)
    vi.mocked(catalogService.updateProduct).mockRejectedValueOnce(new ApiError('Stok sudah berubah.', 409, 'STOCK_UPDATE_CONFLICT'))
    render(<AdminCatalogPage />)
    let section = await openProductForEdit(user)

    await user.clear(within(section).getByLabelText('Stok fisik'))
    await user.type(within(section).getByLabelText('Stok fisik'), '14')
    await user.type(within(section).getByLabelText('Alasan perubahan stok'), 'Penyesuaian')
    await user.click(within(section).getByRole('button', { name: 'Simpan' }))

    expect(await screen.findByRole('alert')).toHaveTextContent(/stok produk sudah berubah/i)
    expect(catalogService.updateProduct).toHaveBeenCalledTimes(1)
    await user.click(screen.getByRole('button', { name: 'Muat ulang data produk' }))

    await waitFor(() => expect(catalogService.adminListProducts).toHaveBeenCalledTimes(2))
    section = productSection()
    expect(within(section).getByLabelText('Stok fisik')).toHaveValue(12)
    expect(within(section).queryByLabelText('Alasan perubahan stok')).not.toBeInTheDocument()
    expect(catalogService.updateProduct).toHaveBeenCalledTimes(1)

    await user.clear(within(section).getByLabelText('Stok fisik'))
    await user.type(within(section).getByLabelText('Stok fisik'), '15')
    await user.type(within(section).getByLabelText('Alasan perubahan stok'), 'Hitung ulang')
    await user.click(within(section).getByRole('button', { name: 'Simpan' }))

    await waitFor(() => expect(catalogService.updateProduct).toHaveBeenCalledTimes(2))
    expect(catalogService.updateProduct).toHaveBeenLastCalledWith(12, expect.objectContaining({
      stock_on_hand: 15,
      expected_stock_on_hand: 12,
      stock_change_reason: 'Hitung ulang',
    }))
  })

  it('prevents double submission while creating a product and shows loading state', async () => {
    const user = userEvent.setup()
    let resolveCreate!: (value: unknown) => void
    vi.mocked(catalogService.createProduct).mockImplementationOnce(() => new Promise((resolve) => {
      resolveCreate = resolve
    }) as never)

    render(<AdminCatalogPage />)
    await screen.findByText('Kopi Lokal')
    const section = productSection()

    await user.type(within(section).getByLabelText('Nama'), 'Teh Hijau')
    await user.type(within(section).getByLabelText('SKU'), 'TEH-01')
    const submitButton = within(section).getByRole('button', { name: 'Simpan' })

    await user.click(submitButton)
    expect(submitButton).toBeDisabled()
    expect(submitButton).toHaveTextContent('Menyimpan...')
    await user.click(submitButton)
    expect(catalogService.createProduct).toHaveBeenCalledTimes(1)

    resolveCreate({ data: { product: { ...product(), id: 99, name: 'Teh Hijau', sku: 'TEH-01' } } })
    expect(await screen.findByText('Produk berhasil disimpan.')).toBeInTheDocument()
    expect(within(section).getByRole('button', { name: 'Simpan' })).not.toBeDisabled()
  })

  it('creates a product and uploads its image when both succeed', async () => {
    const user = userEvent.setup()
    const created = { ...product(), id: 45, name: 'Gula Aren', sku: 'GULA-45' }
    vi.mocked(catalogService.createProduct).mockResolvedValueOnce({ data: { product: created } } as never)
    const file = new File(['img'], 'gula.png', { type: 'image/png' })

    render(<AdminCatalogPage />)
    await screen.findByText('Kopi Lokal')
    const section = productSection()

    await user.type(within(section).getByLabelText('Nama'), 'Gula Aren')
    await user.type(within(section).getByLabelText('SKU'), 'GULA-45')
    await user.upload(within(section).getByLabelText('Gambar'), file)
    await user.click(within(section).getByRole('button', { name: 'Simpan' }))

    await waitFor(() => expect(catalogService.createProduct).toHaveBeenCalledTimes(1))
    expect(catalogService.uploadImage).toHaveBeenCalledWith(45, file, 'Gula Aren')
    expect(await screen.findByText('Produk berhasil disimpan.')).toBeInTheDocument()
  })

  it('preserves the created product and retries image upload without creating a duplicate', async () => {
    const user = userEvent.setup()
    const created = { ...product(), id: 77, name: 'Madu Hutan', sku: 'MADU-77' }
    vi.mocked(catalogService.createProduct).mockResolvedValueOnce({ data: { product: created } } as never)
    vi.mocked(catalogService.uploadImage)
      .mockRejectedValueOnce(new Error('Upload gambar gagal di server.'))
      .mockResolvedValueOnce(undefined)
    const file = new File(['img'], 'madu.png', { type: 'image/png' })

    render(<AdminCatalogPage />)
    await screen.findByText('Kopi Lokal')
    const section = productSection()

    await user.type(within(section).getByLabelText('Nama'), 'Madu Hutan')
    await user.type(within(section).getByLabelText('SKU'), 'MADU-77')
    await user.upload(within(section).getByLabelText('Gambar'), file)
    await user.click(within(section).getByRole('button', { name: 'Simpan' }))

    expect(await screen.findByText('Produk berhasil disimpan, tetapi unggah gambar gagal.')).toBeInTheDocument()
    expect(screen.getByRole('alert')).toHaveTextContent('Upload gambar gagal di server.')
    expect(screen.queryByText('Produk gagal disimpan.')).not.toBeInTheDocument()

    await user.click(screen.getByRole('button', { name: 'Coba unggah gambar lagi' }))
    await waitFor(() => expect(catalogService.uploadImage).toHaveBeenCalledTimes(2))
    expect(catalogService.uploadImage).toHaveBeenLastCalledWith(77, file, 'Madu Hutan')
    expect(catalogService.createProduct).toHaveBeenCalledTimes(1)
    expect(await screen.findByText('Gambar produk berhasil diunggah.')).toBeInTheDocument()
  })

  it('removes a product image and shows loading/error states safely', async () => {
    const user = userEvent.setup()
    const withImage: Product = {
      ...product(),
      images: [{ id: 301, url: '/img/301.png', alt_text: 'Foto Kopi', position: 0 }],
    }
    vi.mocked(catalogService.adminListProducts).mockResolvedValue(listResponse([withImage]) as never)

    render(<AdminCatalogPage />)
    const deleteButton = await screen.findByRole('button', { name: 'Hapus gambar' })
    await user.click(deleteButton)

    await waitFor(() => expect(catalogService.deleteImage).toHaveBeenCalledWith(12, 301))
    expect(await screen.findByText('Gambar berhasil dihapus.')).toBeInTheDocument()

    vi.mocked(catalogService.adminListCategories).mockRejectedValueOnce(new Error('Katalog tidak tersedia.'))
    vi.mocked(catalogService.deleteImage).mockRejectedValueOnce(new Error('Gagal hapus gambar.'))
    await user.click(await screen.findByRole('button', { name: 'Hapus gambar' }))
    expect(await screen.findByRole('alert')).toHaveTextContent('Gagal hapus gambar.')
  })
})
