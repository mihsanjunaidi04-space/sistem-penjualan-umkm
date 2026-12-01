require "rails_helper"

RSpec.describe "Admin inventory movements API", type: :request do
  def auth_headers(user)
    { "Authorization" => "Bearer #{JwtService.encode({ user_id: user.id, role: user.role })}" }
  end

  def user(role:, email:)
    User.create!(name: role == "admin" ? "Inventory Admin" : "Inventory Customer", email:, password: "password123", role:)
  end

  def product(name:, sku:)
    category = Category.create!(name: "Category #{sku}", slug: "category-#{sku.downcase}")
    Product.create!(category:, name:, slug: name.parameterize, sku:, price: 1000, stock_on_hand: 10, reserved_stock: 0)
  end

  def movement(product:, admin:, type:, quantity:, at:, notes: nil)
    InventoryMovement.create!(product:, movement_type: type, quantity:, stock_before: 10, stock_after: 10 + quantity, notes:, created_by: admin, created_at: at)
  end

  let(:admin) { user(role: "admin", email: "inventory-history-admin@example.com") }
  let(:customer) { user(role: "customer", email: "inventory-history-customer@example.com") }

  it "requires an authenticated admin" do
    get "/admin/inventory-movements"
    expect(response).to have_http_status(:unauthorized)

    get "/admin/inventory-movements", headers: auth_headers(customer)
    expect(response).to have_http_status(:forbidden)
  end

  it "filters by product, movement type, and inclusive WITA dates with stable pagination" do
    first_product = product(name: "Product A", sku: "HIST-A")
    second_product = product(name: "Product B", sku: "HIST-B")
    period = ReportingPeriod.new(from: "2026-05-10", to: "2026-05-10")
    first = movement(product: first_product, admin:, type: "stock_in", quantity: 2, at: period.start_at + 1.hour, notes: "Received")
    second = movement(product: first_product, admin:, type: "reservation", quantity: -1, at: period.start_at + 1.hour)
    movement(product: second_product, admin:, type: "stock_out", quantity: -2, at: period.start_at - 1.second)
    movement(product: second_product, admin:, type: "stock_in", quantity: 3, at: period.end_at)

    get "/admin/inventory-movements", params: { product_id: first_product.id, movement_type: "stock_in", from: "2026-05-10", to: "2026-05-10", per_page: 1 }, headers: auth_headers(admin)

    expect(response).to have_http_status(:ok)
    json = JSON.parse(response.body)
    expect(json.dig("data", "movements").map { |item| item["id"] }).to eq([ first.id ])
    expect(json.dig("data", "pagination")).to eq("page" => 1, "per_page" => 1, "total_count" => 1, "total_pages" => 1)
    expect(json.dig("data", "movements", 0)).to include(
      "product" => { "id" => first_product.id, "name" => first_product.name, "sku" => first_product.sku },
      "movement_type" => "stock_in", "quantity" => 2, "stock_before" => 10, "stock_after" => 12,
      "notes" => "Received", "created_by" => { "id" => admin.id, "name" => admin.name }
    )
    expect(json.dig("data", "movements", 0).keys).not_to include("email", "password_digest", "user")

    get "/admin/inventory-movements", params: { product_id: first_product.id, from: "2026-05-10", to: "2026-05-10", per_page: 1 }, headers: auth_headers(admin)
    expect(JSON.parse(response.body).dig("data", "movements").map { |item| item["id"] }).to eq([ second.id ])

    get "/admin/inventory-movements", params: { product_id: first_product.id, from: "2026-05-10", to: "2026-05-10", per_page: 1, page: 2 }, headers: auth_headers(admin)
    expect(JSON.parse(response.body).dig("data", "movements").map { |item| item["id"] }).to eq([ first.id ])
  end

  it "rejects invalid filters and invalid date ranges" do
    product(name: "Filter Product", sku: "HIST-C")

    [
      { product_id: "x" },
      { product_id: 999_999 },
      { movement_type: "unknown" },
      { per_page: 101 },
      { from: "2026-05-11", to: "2026-05-10" },
      { from: "2026-02-30", to: "2026-03-01" },
      { from: "2026-01-01", to: "2027-01-02" }
    ].each do |filters|
      get "/admin/inventory-movements", params: filters, headers: auth_headers(admin)
      expect(response).to have_http_status(:unprocessable_content), "expected #{filters.inspect} to be rejected"
    end
  end
end
