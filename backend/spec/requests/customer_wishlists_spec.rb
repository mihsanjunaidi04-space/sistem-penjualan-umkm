require "rails_helper"
require "timeout"

RSpec.describe "Customer wishlist API", type: :request do
  before do
    @user_ids = []
    @category_ids = []
    @product_ids = []
  end

  after do
    wishlist_ids = Wishlist.where(user_id: @user_ids).select(:id)
    WishlistItem.where(wishlist_id: wishlist_ids).delete_all
    Wishlist.where(user_id: @user_ids).delete_all
    Product.where(id: @product_ids).delete_all
    Category.where(id: @category_ids).delete_all
    User.where(id: @user_ids).delete_all
  end

  def create_user(role: "customer")
    user = User.create!(name: "Wishlist #{role}", email: "wishlist-#{role}-#{SecureRandom.hex(5)}@example.com", password: "password123", role:)
    @user_ids << user.id
    user
  end

  def create_product(active: true, category_active: true)
    suffix = SecureRandom.hex(5)
    category = Category.create!(name: "Wishlist Category #{suffix}", slug: "wishlist-category-#{suffix}", is_active: category_active)
    @category_ids << category.id
    product = Product.create!(category:, name: "Wishlist Product #{suffix}", slug: "wishlist-product-#{suffix}", sku: "WISH-#{suffix}", price: 12500, stock_on_hand: 5, reserved_stock: 1, is_active: active)
    @product_ids << product.id
    product
  end

  def auth_headers(user)
    { "Authorization" => "Bearer #{JwtService.encode({ user_id: user.id, role: user.role })}" }
  end

  def concurrent_adds(user:, product:)
    ready = Queue.new
    start = Queue.new
    connection_ids = Queue.new
    results = Queue.new
    threads = 2.times.map do
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do |connection|
          connection_ids << [ connection.object_id, connection.raw_connection.object_id ]
          ready << true
          start.pop
          session = ActionDispatch::Integration::Session.new(Rails.application)
          session.post("/customer/wishlist/items", params: { product_id: product.id }, headers: auth_headers(user), as: :json)
          results << [ session.response.status, JSON.parse(session.response.body) ]
        end
      rescue StandardError => error
        results << error
      end
    end

    2.times { Timeout.timeout(10) { ready.pop } }
    2.times { start << true }
    threads.each do |thread|
      thread.join(10)
      raise "Concurrent wishlist request did not finish" if thread.alive?
    end

    ids = 2.times.map { Timeout.timeout(10) { connection_ids.pop } }
    expect(ids.uniq.length).to eq(2), "Expected independent SQLite connections, got #{ids.inspect}"
    outcomes = 2.times.map { Timeout.timeout(10) { results.pop } }
    raise outcomes.find { |outcome| outcome.is_a?(Exception) } if outcomes.any? { |outcome| outcome.is_a?(Exception) }

    outcomes
  ensure
    threads&.each(&:kill)
    threads&.each(&:join)
  end

  it "returns an empty wishlist without creating a row" do
    customer = create_user

    get "/customer/wishlist", headers: auth_headers(customer)

    expect(response).to have_http_status(:ok)
    expect(JSON.parse(response.body).dig("data", "items")).to eq([])
    expect(Wishlist.exists?(user_id: customer.id)).to be(false)
  end

  it "requires a customer and rejects other roles" do
    get "/customer/wishlist"
    expect(response).to have_http_status(:unauthorized)

    admin = create_user(role: "admin")
    get "/customer/wishlist", headers: auth_headers(admin)
    expect(response).to have_http_status(:forbidden)
  end

  it "lists current catalog data from only the current customer's wishlist" do
    customer = create_user
    another_customer = create_user
    product = create_product
    own_item, = WishlistItemService.add(user: customer, product:)
    other_item, = WishlistItemService.add(user: another_customer, product: create_product)

    get "/customer/wishlist", headers: auth_headers(customer)

    expect(response).to have_http_status(:ok)
    json = JSON.parse(response.body)
    expect(json.dig("data", "items").map { |item| item["id"] }).to eq([ own_item.id ])
    expect(json.dig("data", "items", 0, "product")).to include(
      "id" => product.id, "name" => product.name, "price" => product.price,
      "available_stock" => 4, "is_active" => true
    )
    expect(json.dig("data", "items", 0, "available")).to be(true)
    expect(json.dig("data", "items", 0).keys).not_to include("user_id", "wishlist_id", "email", "redemption")
    expect(JSON.parse(response.body).to_json).not_to include(another_customer.email)
  end

  it "keeps an inactive product in the wishlist and marks it unavailable" do
    customer = create_user
    product = create_product
    item, = WishlistItemService.add(user: customer, product:)
    product.update!(is_active: false)

    get "/customer/wishlist", headers: auth_headers(customer)

    expect(response).to have_http_status(:ok)
    expect(JSON.parse(response.body).dig("data", "items", 0)).to include("id" => item.id, "available" => false)
    expect(JSON.parse(response.body).dig("data", "items", 0, "product", "images")).to eq([])
  end

  it "adds an active product and ignores client-supplied ownership fields" do
    customer = create_user
    another_customer = create_user
    product = create_product

    post "/customer/wishlist/items", params: { product_id: product.id, user_id: another_customer.id, wishlist_id: 999 }, headers: auth_headers(customer), as: :json

    expect(response).to have_http_status(:created)
    json = JSON.parse(response.body)
    expect(json.dig("data", "item", "product", "id")).to eq(product.id)
    expect(Wishlist.find_by!(user_id: customer.id).wishlist_items.count).to eq(1)
    expect(Wishlist.exists?(user_id: another_customer.id)).to be(false)
  end

  it "returns the same item for a duplicate add" do
    customer = create_user
    product = create_product

    post "/customer/wishlist/items", params: { product_id: product.id }, headers: auth_headers(customer), as: :json
    first_id = JSON.parse(response.body).dig("data", "item", "id")
    expect(response).to have_http_status(:created)

    post "/customer/wishlist/items", params: { product_id: product.id }, headers: auth_headers(customer), as: :json

    expect(response).to have_http_status(:ok)
    expect(JSON.parse(response.body).dig("data", "item", "id")).to eq(first_id)
    expect(WishlistItem.count).to eq(1)
  end

  it "returns not found for a missing product and unavailable for an inactive product" do
    customer = create_user
    post "/customer/wishlist/items", params: { product_id: 999_999_999 }, headers: auth_headers(customer), as: :json
    expect(response).to have_http_status(:not_found)
    expect(JSON.parse(response.body).dig("error", "code")).to eq("PRODUCT_NOT_FOUND")

    inactive_product = create_product(active: false)
    post "/customer/wishlist/items", params: { product_id: inactive_product.id }, headers: auth_headers(customer), as: :json
    expect(response).to have_http_status(:unprocessable_content)
    expect(JSON.parse(response.body).dig("error", "code")).to eq("PRODUCT_UNAVAILABLE")
    expect(Wishlist.exists?(user_id: customer.id)).to be(false)
  end

  it "deletes an owned item and hides items owned by another customer" do
    customer = create_user
    another_customer = create_user
    own_item, = WishlistItemService.add(user: customer, product: create_product)
    other_item, = WishlistItemService.add(user: another_customer, product: create_product)

    delete "/customer/wishlist/items/#{other_item.id}", headers: auth_headers(customer)
    expect(response).to have_http_status(:not_found)
    expect(WishlistItem.exists?(other_item.id)).to be(true)

    delete "/customer/wishlist/items/#{own_item.id}", headers: auth_headers(customer)
    expect(response).to have_http_status(:no_content)
    expect(WishlistItem.exists?(own_item.id)).to be(false)
  end

  uses_transaction "does not duplicate items under simultaneous customer requests"
  it "does not duplicate items under simultaneous customer requests" do
    customer = create_user
    product = create_product

    outcomes = concurrent_adds(user: customer, product:)

    expect(outcomes.map(&:first).sort).to eq([ 200, 201 ])
    expect(outcomes.map { |status, body| body.dig("data", "item", "id") }.uniq.length).to eq(1)
    expect(Wishlist.where(user_id: customer.id).count).to eq(1)
    expect(WishlistItem.where(product_id: product.id).count).to eq(1)
  end

  it "does not create wishlist state for invalid or unauthenticated additions" do
    customer = create_user
    product = create_product
    post "/customer/wishlist/items", params: { product_id: "not-an-id" }, headers: auth_headers(customer), as: :json
    expect(response).to have_http_status(:bad_request)
    expect(Wishlist.exists?(user_id: customer.id)).to be(false)

    post "/customer/wishlist/items", params: { product_id: product.id }, as: :json
    expect(response).to have_http_status(:unauthorized)
    expect(Wishlist.exists?(user_id: customer.id)).to be(false)
  end
end
