require "rails_helper"
require "timeout"

RSpec.describe "Reviews API", type: :request do
  def user(role: "customer", active: true)
    User.create!(name: "Review User #{SecureRandom.hex(4)}", email: "review-#{SecureRandom.hex(5)}@example.com", password: "password123", role:, is_active: active)
  end

  def headers(record)
    { "Authorization" => "Bearer #{JwtService.encode({ user_id: record.id, role: record.role })}" }
  end

  def purchase(owner: user, order_status: "completed", payment_status: "paid", verified_at: Time.current, active_product: true)
    suffix = SecureRandom.hex(4)
    category = Category.create!(name: "Review Category #{suffix}", slug: "review-category-#{suffix}")
    product = Product.create!(category:, name: "Review Product #{suffix}", slug: "review-product-#{suffix}", sku: "REV-#{suffix}", price: 5_000, stock_on_hand: 5, reserved_stock: 0, is_active: active_product)
    shipping = ShippingMethod.create!(name: "Review Shipping #{suffix}", estimated_days: 2, cost: 0, is_active: true)
    order = Order.create!(order_number: "REV-#{suffix}", user: owner, shipping_method: shipping, status: order_status, subtotal: 5_000, total_amount: 5_000, payment_deadline_at: 12.hours.from_now, completed_at: order_status == "completed" ? Time.current : nil)
    payment = Payment.create!(order:, payment_method: "manual_transfer", amount: 5_000, status: payment_status, verified_at:)
    item = OrderItem.create!(order:, product:, product_name_snapshot: product.name, sku_snapshot: product.sku, unit_price: 5_000, quantity: 1, subtotal: 5_000)
    [ order, payment, item, product ]
  end

  def post_review(item, owner, payload = { rating: 5, comment: "Bagus" })
    post "/customer/order-items/#{item.id}/review", params: payload, headers: headers(owner), as: :json
  end

  it "requires customer authentication for customer routes and rejects admins" do
    get "/customer/reviews/eligible"
    expect(response).to have_http_status(:unauthorized)
    admin = user(role: "admin")
    get "/customer/reviews", headers: headers(admin)
    expect(response).to have_http_status(:forbidden)
    post "/customer/order-items/1/review", params: { rating: 5 }, headers: headers(admin), as: :json
    expect(response).to have_http_status(:forbidden)
  end

  it "lists only eligible unreviewed order items owned by the customer" do
    owner = user
    _order, _payment, eligible, = purchase(owner:)
    _, _, uncompleted, = purchase(owner:, order_status: "processing")
    _, _, refunded, = purchase(owner:, payment_status: "refunded")
    _, _, cancelled, = purchase(owner:, order_status: "cancelled")
    _review_order, _review_payment, reviewed_item, = purchase(owner:)
    Review.create!(user: owner, product: reviewed_item.product, order_item: reviewed_item, rating: 4)
    other_owner = user
    _, _, foreign, = purchase(owner: other_owner)

    get "/customer/reviews/eligible", headers: headers(owner)

    expect(response).to have_http_status(:ok)
    ids = JSON.parse(response.body).dig("data", "items").map { |row| row["order_item_id"] }
    expect(ids).to eq([ eligible.id ])
    expect(ids).not_to include(uncompleted.id, refunded.id, cancelled.id, reviewed_item.id, foreign.id)
  end

  it "creates a verified purchase review using server-derived ownership and product" do
    owner = user
    _order, _payment, item, = purchase(owner:)
    other = user

    post_review(item, owner, rating: 5, comment: "  Bagus sekali  ", user_id: other.id, product_id: 999_999, order_id: 999_999, is_visible: false)

    expect(response).to have_http_status(:created)
    review = Review.find(JSON.parse(response.body).dig("data", "review", "id"))
    expect(review).to have_attributes(user_id: owner.id, product_id: item.product_id, order_item_id: item.id, rating: 5, comment: "Bagus sekali", is_visible: true)
    expect(JSON.parse(response.body).to_json).not_to include(owner.email, other.email)
  end

  it "accepts rating boundaries and optional blank comments" do
    owner = user
    item_one = purchase(owner:)[2]
    item_two = purchase(owner:)[2]
    post_review(item_one, owner, rating: 1, comment: "")
    expect(response).to have_http_status(:created)
    expect(JSON.parse(response.body).dig("data", "review", "comment")).to be_nil

    post_review(item_two, owner, rating: 5)
    expect(response).to have_http_status(:created)
  end

  it "rejects noninteger and out-of-range ratings and oversized comments" do
    [ 0, 6, 2.5, "4" ].each do |rating|
      item = purchase(owner: user)[2]
      post_review(item, item.order.user, rating:)
      expected_status = rating.is_a?(Integer) ? :unprocessable_content : :bad_request
      expect(response).to have_http_status(expected_status)
    end

    owner = user
    long_comment = "x" * 2_001
    item = purchase(owner:)[2]
    post_review(item, owner, rating: 4, comment: long_comment)
    expect(response).to have_http_status(:unprocessable_content)
    expect(JSON.parse(response.body).dig("error", "code")).to eq("VALIDATION_ERROR")
  end

  it "rejects comments that are not plain strings" do
    owner = user
    item = purchase(owner:)[2]
    post_review(item, owner, rating: 5, comment: { html: "<b>not allowed</b>" })

    expect(response).to have_http_status(:bad_request)
    expect(JSON.parse(response.body).dig("error", "code")).to eq("INVALID_REQUEST")
    expect(Review.exists?(order_item_id: item.id)).to be(false)
  end

  it "accepts a 2000 character comment" do
    owner = user
    item = purchase(owner:)[2]
    post_review(item, owner, rating: 3, comment: "x" * 2_000)
    expect(response).to have_http_status(:created)
    expect(JSON.parse(response.body).dig("data", "review", "comment").length).to eq(2_000)
  end

  it "rejects ineligible, cancelled, refunded, and foreign order items without revealing ownership" do
    owner = user
    processing = purchase(owner:, order_status: "processing")[2]
    cancelled = purchase(owner:, order_status: "cancelled")[2]
    refunded = purchase(owner:, payment_status: "refunded")[2]
    unpaid_order, unpaid_payment, unpaid = purchase(owner:)
    unpaid_order.update!(status: "completed")
    unpaid_payment.update!(status: "pending", verified_at: nil)
    unverified_order, unverified_payment, unverified = purchase(owner:)
    unverified_order.update!(status: "completed")
    unverified_payment.update!(verified_at: nil)
    foreign = purchase(owner: user)[2]

    [ processing, cancelled, refunded, unpaid, unverified ].each do |item|
      post_review(item, owner)
      expect(response).to have_http_status(:unprocessable_content)
      expect(JSON.parse(response.body).dig("error", "code")).to eq("REVIEW_NOT_ELIGIBLE")
    end
    post_review(foreign, owner)
    expect(response).to have_http_status(:not_found)
    expect(JSON.parse(response.body).dig("error", "code")).to eq("ORDER_ITEM_NOT_FOUND")
  end

  it "returns conflict for a duplicate review and preserves it after refund" do
    owner = user
    order, payment, item, = purchase(owner:)
    post_review(item, owner)
    expect(response).to have_http_status(:created)
    review_id = JSON.parse(response.body).dig("data", "review", "id")

    post_review(item, owner)
    expect(response).to have_http_status(:conflict)
    expect(JSON.parse(response.body).dig("error", "code")).to eq("REVIEW_ALREADY_EXISTS")

    payment.update!(status: "refunded")
    expect(Review.exists?(review_id)).to be(true)
    expect(order.reload.status).to eq("completed")
  end

  it "allows the owner to edit visible reviews but not foreign or hidden reviews and has no delete route" do
    owner = user
    item = purchase(owner:)[2]
    post_review(item, owner)
    review = Review.find(JSON.parse(response.body).dig("data", "review", "id"))
    other = user

    patch "/customer/reviews/#{review.id}", params: { rating: 2, comment: "Diperbarui", is_visible: false }, headers: headers(owner), as: :json
    expect(response).to have_http_status(:ok)
    expect(review.reload).to have_attributes(rating: 2, comment: "Diperbarui", is_visible: true)

    patch "/customer/reviews/#{review.id}", params: { rating: 1 }, headers: headers(other), as: :json
    expect(response).to have_http_status(:not_found)
    review.update!(is_visible: false)
    patch "/customer/reviews/#{review.id}", params: { rating: 1 }, headers: headers(owner), as: :json
    expect(response).to have_http_status(:not_found)
    delete "/customer/reviews/#{review.id}", headers: headers(owner)
    expect(response).to have_http_status(:not_found)
  end

  it "publishes only visible reviews for active products and keeps inactive-account reviews anonymous and counted" do
    owner = user(active: false)
    _order, _payment, item, product = purchase(owner:)
    review = Review.create!(user: owner, product:, order_item: item, rating: 4, comment: "Publik", is_visible: true)
    hidden_item = purchase(owner: user)[2]
    Review.create!(user: hidden_item.order.user, product: hidden_item.product, order_item: hidden_item, rating: 1, is_visible: false)

    get "/products/#{product.slug}/reviews"
    expect(response).to have_http_status(:ok)
    json = JSON.parse(response.body)
    expect(json.dig("data", "product", "rating_average")).to eq(4.0)
    expect(json.dig("data", "product", "rating_count")).to eq(1)
    expect(json.dig("data", "reviews").map { |row| row["id"] }).to eq([ review.id ])
    expect(json.dig("data", "reviews", 0, "author_label")).to eq("Pembeli terverifikasi")
    expect(json.to_json).not_to include(owner.email, owner.name)

    product.update!(is_active: false)
    get "/products/#{product.slug}/reviews"
    expect(response).to have_http_status(:not_found)
    product.update!(is_active: true)
    get "/products/#{product.slug}/reviews"
    expect(response).to have_http_status(:ok)
    expect(JSON.parse(response.body).dig("data", "product", "rating_count")).to eq(1)
  end

  it "limits review creation to five per customer per hour and returns Retry-After" do
    owner = user
    5.times do
      item = purchase(owner:)[2]
      post_review(item, owner)
      expect(response).to have_http_status(:created)
    end
    blocked_item = purchase(owner:)[2]
    post_review(blocked_item, owner)
    expect(response).to have_http_status(:too_many_requests)
    expect(response.headers["Retry-After"].to_i).to be_positive
    expect(JSON.parse(response.body).dig("error", "code")).to eq("REVIEW_RATE_LIMITED")
    expect(Review.exists?(order_item_id: blocked_item.id)).to be(false)
  end

  it "fails closed when review rate-limit storage is unavailable" do
    owner = user
    item = purchase(owner:)[2]
    allow(AuthRateLimitCounter).to receive(:create_or_find_by!).and_raise(ActiveRecord::StatementTimeout, "database busy")

    post_review(item, owner)

    expect(response).to have_http_status(:service_unavailable)
    expect(JSON.parse(response.body).dig("error", "code")).to eq("REVIEW_RATE_LIMIT_UNAVAILABLE")
    expect(Review.exists?(order_item_id: item.id)).to be(false)
  end

  it "requires admin authorization and records moderation atomically" do
    admin = user(role: "admin")
    customer = user
    item = purchase(owner: customer)[2]
    review = Review.create!(user: customer, product: item.product, order_item: item, rating: 4)
    before_count = AuditLog.where(resource_type: "Review", resource_id: review.id.to_s).count

    get "/admin/reviews"
    expect(response).to have_http_status(:unauthorized)
    get "/admin/reviews", headers: headers(customer)
    expect(response).to have_http_status(:forbidden)

    patch "/admin/reviews/#{review.id}", params: { is_visible: false, reason: "Tidak pantas", rating: 1, comment: "Tampered" }, headers: headers(admin), as: :json
    expect(response).to have_http_status(:ok)
    expect(review.reload).to have_attributes(is_visible: false, rating: 4, comment: nil)
    log = AuditLog.where(resource_type: "Review", resource_id: review.id.to_s).order(:id).last
    expect(log).to have_attributes(user_id: admin.id, action: "review_hidden")
    expect(JSON.parse(log.metadata)).to include("reason" => "Tidak pantas", "is_visible" => false)
    expect(AuditLog.where(resource_type: "Review", resource_id: review.id.to_s).count).to eq(before_count + 1)
    patch "/admin/reviews/#{review.id}", params: { is_visible: true, reason: "Koreksi moderasi" }, headers: headers(admin), as: :json
    expect(response).to have_http_status(:ok)
    expect(review.reload.is_visible).to be(true)
    expect(AuditLog.where(resource_type: "Review", resource_id: review.id.to_s).count).to eq(before_count + 2)
    expect(AuditLog.where(resource_type: "Review", resource_id: review.id.to_s).order(:id).last.action).to eq("review_unhidden")
  end

  it "rejects blank moderation reason and rolls visibility back when audit logging fails" do
    admin = user(role: "admin")
    customer = user
    item = purchase(owner: customer)[2]
    review = Review.create!(user: customer, product: item.product, order_item: item, rating: 4)

    patch "/admin/reviews/#{review.id}", params: { is_visible: false, reason: "  " }, headers: headers(admin), as: :json
    expect(response).to have_http_status(:unprocessable_content)
    expect(review.reload.is_visible).to be(true)

    allow(AuditLog).to receive(:create!).and_raise(ActiveRecord::RecordInvalid.new(AuditLog.new))
    patch "/admin/reviews/#{review.id}", params: { is_visible: false, reason: "Policy" }, headers: headers(admin), as: :json
    expect(response).to have_http_status(:unprocessable_content)
    expect(review.reload.is_visible).to be(true)
  end

  uses_transaction "serializes concurrent duplicate review requests"
  it "serializes concurrent duplicate review requests" do
    owner = user
    item = purchase(owner:)[2]
    ready = Queue.new
    start = Queue.new
    results = Queue.new
    connection_ids = Queue.new
    threads = 2.times.map do
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do |connection|
          connection_ids << [ connection.object_id, connection.raw_connection.object_id ]
          ready << true
          start.pop
          session = ActionDispatch::Integration::Session.new(Rails.application)
          session.post("/customer/order-items/#{item.id}/review", params: { rating: 5 }, headers: headers(owner), as: :json)
          results << [ session.response.status, session.response.body ]
        end
      rescue StandardError => error
        results << error
      end
    end
    2.times { Timeout.timeout(10) { ready.pop } }
    2.times { start << true }
    threads.each { |thread| thread.join(10); raise "Concurrent request timed out" if thread.alive? }
    ids = 2.times.map { Timeout.timeout(10) { connection_ids.pop } }
    expect(ids.uniq.length).to eq(2)
    outcomes = 2.times.map { Timeout.timeout(10) { results.pop } }
    raise outcomes.find { |outcome| outcome.is_a?(Exception) } if outcomes.any? { |outcome| outcome.is_a?(Exception) }
    expect(outcomes.map(&:first).sort).to eq([ 201, 409 ])
    expect(Review.where(order_item_id: item.id).count).to eq(1)
  ensure
    threads&.each(&:kill)
    threads&.each(&:join)
  end
end
