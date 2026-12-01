require 'rails_helper'
require 'tempfile'

RSpec.describe 'Product catalog API', type: :request do
  def auth_headers(user)
    { 'Authorization' => "Bearer #{JwtService.encode({ user_id: user.id, role: user.role })}" }
  end

  def admin
    @admin ||= User.create!(name: 'Catalog Admin', email: 'catalog-admin@example.com', password: 'password123', role: 'admin')
  end

  def customer
    @customer ||= User.create!(name: 'Catalog Customer', email: 'catalog-customer@example.com', password: 'password123', role: 'customer')
  end

  def category(attributes = {})
    Category.create!({ name: 'Makanan', slug: 'makanan', description: 'Produk makanan' }.merge(attributes))
  end

  def product(category_record, attributes = {})
    Product.create!({ category: category_record, name: 'Keripik Singkong', slug: 'keripik-singkong', sku: 'KS-001', price: 15000, stock_on_hand: 10, reserved_stock: 2, is_active: true }.merge(attributes))
  end

  describe 'public catalog' do
    it 'lists only active categories and products, with search and category filter' do
      active_category = category
      inactive_category = category(name: 'Rahasia', slug: 'rahasia', is_active: false)
      product(active_category)
      product(active_category, name: 'Teh Botol', slug: 'teh-botol', sku: 'TB-001')
      product(inactive_category, name: 'Tidak Tampil', slug: 'tidak-tampil', sku: 'NT-001')
      Product.create!(category: active_category, name: 'Nonaktif', slug: 'nonaktif', sku: 'NA-001', price: 1000, is_active: false)

      get '/categories'
      expect(response).to have_http_status(:ok)
      category_slugs = JSON.parse(response.body).dig('data', 'categories').map { |item| item['slug'] }
      expect(category_slugs).to include('makanan')
      expect(category_slugs).not_to include('rahasia')

      get '/products', params: { q: 'teh', category: 'makanan' }
      json = JSON.parse(response.body)
      expect(json['data']['products'].map { |item| item['slug'] }).to eq([ 'teh-botol' ])
      expect(json['data']['products'].first['data']).to be_nil
      expect(json['data']['products'].first['available_stock']).to eq(8)
    end

    it 'does not expose inactive product or category detail' do
      inactive_category = category(is_active: false)
      inactive_product = product(inactive_category, is_active: false)

      get "/products/#{inactive_product.slug}"
      expect(response).to have_http_status(:not_found)

      get "/categories/#{inactive_category.slug}"
      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'admin catalog' do
    it 'rejects customer and unauthenticated admin requests' do
      post '/admin/categories', params: { name: 'Minuman' }, as: :json
      expect(response).to have_http_status(:unauthorized)

      post '/admin/categories', params: { name: 'Minuman' }, headers: auth_headers(customer), as: :json
      expect(response).to have_http_status(:forbidden)
    end

    it 'creates and updates categories with validation' do
      post '/admin/categories', params: { name: 'Minuman', description: 'Segar', is_active: true }, headers: auth_headers(admin), as: :json
      expect(response).to have_http_status(:created)
      category_id = JSON.parse(response.body).dig('data', 'category', 'id')

      patch "/admin/categories/#{category_id}", params: { name: '' }, headers: auth_headers(admin), as: :json
      expect(response).to have_http_status(:unprocessable_content)

      patch "/admin/categories/#{category_id}", params: { is_active: false }, headers: auth_headers(admin), as: :json
      expect(response).to have_http_status(:ok)
      expect(JSON.parse(response.body).dig('data', 'category', 'is_active')).to be(false)
    end

    it 'creates, updates, filters, and validates products' do
      category_record = category
      post '/admin/products', params: { category_id: category_record.id, name: 'Kopi', sku: 'KP-001', price: 25000, stock_on_hand: 5, reserved_stock: 0, is_active: true }, headers: auth_headers(admin), as: :json
      expect(response).to have_http_status(:created)
      product_id = JSON.parse(response.body).dig('data', 'product', 'id')
      initial_movement = InventoryMovement.find_by!(product_id: product_id)
      expect(initial_movement).to have_attributes(movement_type: 'stock_in', quantity: 5, stock_before: 0, stock_after: 5, created_by: admin)

      post '/admin/products', params: { category_id: 999_999, name: 'Invalid', sku: 'INV-001', price: -1, stock_on_hand: 1, reserved_stock: 0 }, headers: auth_headers(admin), as: :json
      expect(response).to have_http_status(:unprocessable_content)

      get '/admin/products', params: { category_id: category_record.id, q: 'kopi' }, headers: auth_headers(admin)
      expect(JSON.parse(response.body).dig('data', 'products').length).to eq(1)

      patch "/admin/products/#{product_id}", params: { stock_on_hand: 2, expected_stock_on_hand: 5, stock_change_reason: "  Cycle count  ", reserved_stock: 3 }, headers: auth_headers(admin), as: :json
      expect(response).to have_http_status(:ok)
      updated_product = Product.find(product_id)
      expect(updated_product).to have_attributes(stock_on_hand: 2, reserved_stock: 0)
      expect(updated_product.inventory_movements.order(:id).last).to have_attributes(movement_type: 'stock_out', quantity: -3, stock_before: 5, stock_after: 2, notes: "Cycle count")

      patch "/admin/products/#{product_id}", params: { is_active: false }, headers: auth_headers(admin), as: :json
      expect(response).to have_http_status(:ok)
      get '/products', params: { q: 'kopi' }
      expect(JSON.parse(response.body).dig('data', 'products')).to be_empty
    end

    it 'records admin stock increases and decreases with the stock change' do
      product_record = product(category, stock_on_hand: 10, reserved_stock: 2)

      patch "/admin/products/#{product_record.id}", params: { stock_on_hand: 15, expected_stock_on_hand: 10, stock_change_reason: "  Stock received  " }, headers: auth_headers(admin), as: :json
      expect(response).to have_http_status(:ok)
      expect(product_record.reload).to have_attributes(stock_on_hand: 15, reserved_stock: 2)
      expect(product_record.inventory_movements.last).to have_attributes(movement_type: 'stock_in', quantity: 5, stock_before: 10, stock_after: 15, notes: "Stock received", created_by: admin)

      patch "/admin/products/#{product_record.id}", params: { stock_on_hand: 8, expected_stock_on_hand: 15, stock_change_reason: "  Damaged goods  " }, headers: auth_headers(admin), as: :json
      expect(response).to have_http_status(:ok)
      expect(product_record.reload).to have_attributes(stock_on_hand: 8, reserved_stock: 2)
      expect(product_record.inventory_movements.order(:id).last).to have_attributes(movement_type: 'stock_out', quantity: -7, stock_before: 15, stock_after: 8, notes: "Damaged goods", created_by: admin)
    end

    it 'does not change reserved stock from product parameters or create a zero-delta movement' do
      product_record = product(category, stock_on_hand: 10, reserved_stock: 2)

      patch "/admin/products/#{product_record.id}", params: { name: 'Nama baru', stock_on_hand: 10, expected_stock_on_hand: 10, reserved_stock: 0 }, headers: auth_headers(admin), as: :json

      expect(response).to have_http_status(:ok)
      expect(product_record.reload).to have_attributes(name: 'Nama baru', stock_on_hand: 10, reserved_stock: 2)
      expect(product_record.inventory_movements).to be_empty
    end

    it 'rejects stock below reservations without changing product or movement history' do
      product_record = product(category, stock_on_hand: 10, reserved_stock: 2)

      patch "/admin/products/#{product_record.id}", params: { name: 'Should not persist', stock_on_hand: 1, expected_stock_on_hand: 10, stock_change_reason: "Correction" }, headers: auth_headers(admin), as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(product_record.reload).to have_attributes(name: 'Keripik Singkong', stock_on_hand: 10, reserved_stock: 2)
      expect(product_record.inventory_movements).to be_empty
    end

    it 'rejects missing stock preconditions and stale values without persisting unrelated attributes' do
      product_record = product(category, stock_on_hand: 10, reserved_stock: 2)

      patch "/admin/products/#{product_record.id}", params: { stock_on_hand: 12, stock_change_reason: "Stock count" }, headers: auth_headers(admin), as: :json
      expect(response).to have_http_status(:unprocessable_content)
      expect(product_record.reload.stock_on_hand).to eq(10)
      expect(product_record.inventory_movements).to be_empty

      patch "/admin/products/#{product_record.id}", params: { name: "Must not persist", stock_on_hand: 12, expected_stock_on_hand: 9, stock_change_reason: "Stock count" }, headers: auth_headers(admin), as: :json
      expect(response).to have_http_status(:conflict)
      expect(JSON.parse(response.body).dig("error", "code")).to eq("STOCK_UPDATE_CONFLICT")
      expect(product_record.reload).to have_attributes(name: "Keripik Singkong", stock_on_hand: 10, reserved_stock: 2)
      expect(product_record.inventory_movements).to be_empty
    end

    it 'does not allow a customer to adjust product stock' do
      product_record = product(category)

      patch "/admin/products/#{product_record.id}", params: { stock_on_hand: 20 }, headers: auth_headers(customer), as: :json

      expect(response).to have_http_status(:forbidden)
      expect(product_record.reload.stock_on_hand).to eq(10)
      expect(product_record.inventory_movements).to be_empty
    end

    it 'uploads and removes an allowed product image' do
      product_record = product(category)
      file = Tempfile.new([ 'catalog', '.png' ])
      file.write('fake png bytes')
      file.rewind

      post "/admin/products/#{product_record.id}/images", params: { file: Rack::Test::UploadedFile.new(file.path, 'image/png'), alt_text: 'Keripik' }, headers: auth_headers(admin)
      expect(response).to have_http_status(:created)
      image_id = JSON.parse(response.body).dig('data', 'image', 'id')

      delete "/admin/products/#{product_record.id}/images/#{image_id}", headers: auth_headers(admin)
      expect(response).to have_http_status(:ok)

      invalid_file = Tempfile.new([ 'catalog', '.txt' ])
      invalid_file.write('not an image')
      invalid_file.rewind
      post "/admin/products/#{product_record.id}/images", params: { file: Rack::Test::UploadedFile.new(invalid_file.path, 'image/png') }, headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content)
      invalid_file.close
      invalid_file.unlink
    ensure
      file&.close
      file&.unlink
    end

    it 'does not serve product images outside the storage root' do
      product_record = product(category)
      image = product_record.product_images.create!(storage_key: '../private/proof.png', alt_text: 'Invalid path', position: 0)

      get "/products/#{product_record.slug}/images/#{image.id}"

      expect(response).to have_http_status(:not_found)
    end
  end
end
