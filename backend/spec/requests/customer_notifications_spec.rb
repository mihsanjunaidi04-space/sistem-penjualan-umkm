require "rails_helper"

RSpec.describe "Customer notifications API", type: :request do
  def user(role: "customer")
    User.create!(name: "Notifications #{role}", email: "notifications-#{role}-#{SecureRandom.hex(5)}@example.com", password: "password123", role:)
  end

  def headers(record)
    { "Authorization" => "Bearer #{JwtService.encode({ user_id: record.id, role: record.role })}" }
  end

  def notification(owner, key:, type: "order_created", created_at: Time.current, read_at: nil, data: nil)
    Notification.create!(user: owner, event_key: key, type:, title: "Title", message: "Message", data:, created_at:, updated_at: created_at, read_at:)
  end

  it "requires a customer role and has no global or delete endpoint" do
    get "/customer/notifications"
    expect(response).to have_http_status(:unauthorized)

    admin = user(role: "admin")
    get "/customer/notifications", headers: headers(admin)
    expect(response).to have_http_status(:forbidden)

    delete "/customer/notifications/1", headers: headers(admin)
    expect(response).to have_http_status(:not_found)
  end

  it "lists only the current customer's notifications with deterministic pagination and scoped unread count" do
    customer = user
    other = user
    old = notification(customer, key: "legacy:old", created_at: 1.day.ago)
    latest = notification(customer, key: "legacy:latest", created_at: Time.current, data: '{"order_id":999,"email":"private@example.com"}')
    notification(customer, key: "legacy:read", read_at: Time.current)
    notification(other, key: "legacy:foreign")

    get "/customer/notifications", params: { page: "1", per_page: "1", status: "unread" }, headers: headers(customer)

    expect(response).to have_http_status(:ok)
    json = JSON.parse(response.body)
    expect(json.dig("data", "notifications").map { |row| row["id"] }).to eq([ latest.id ])
    expect(json.dig("data", "unread_count")).to eq(2)
    expect(json.dig("data", "pagination")).to eq("page" => 1, "per_page" => 1, "total_count" => 2, "total_pages" => 2)
    expect(json.to_json).not_to include(other.email)
    expect(json.to_json).not_to include("private@example.com")
    expect(json.dig("data", "notifications", 0, "data")).to eq({})
    expect(old).to be_persisted
  end

  it "returns all statuses in newest-first order with id as a stable tie breaker" do
    customer = user
    timestamp = Time.current
    first = notification(customer, key: "legacy:first", created_at: timestamp)
    second = notification(customer, key: "legacy:second", created_at: timestamp)

    get "/customer/notifications", headers: headers(customer)

    expect(response).to have_http_status(:ok)
    ids = JSON.parse(response.body).dig("data", "notifications").map { |row| row["id"] }
    expect(ids).to eq([ second.id, first.id ])
  end

  it "rejects invalid pagination and status filters" do
    customer = user
    [ { page: "0" }, { page: "1.5" }, { per_page: "101" }, { per_page: "-1" } ].each do |params|
      get "/customer/notifications", params:, headers: headers(customer)
      expect(response).to have_http_status(:unprocessable_content)
      expect(JSON.parse(response.body).dig("error", "code")).to eq("NOTIFICATION_PAGINATION_INVALID")
    end

    get "/customer/notifications", params: { status: "archived" }, headers: headers(customer)
    expect(response).to have_http_status(:unprocessable_content)
    expect(JSON.parse(response.body).dig("error", "code")).to eq("NOTIFICATION_STATUS_INVALID")
  end

  it "marks one notification read idempotently and ignores client-controlled fields" do
    customer = user
    record = notification(customer, key: "legacy:read-one")
    patch "/customer/notifications/#{record.id}/read",
      params: { user_id: user(role: "admin").id, type: "payment_approved", title: "Forged", message: "Forged", data: { order_id: 123 }, read_at: 1.year.ago },
      headers: headers(customer), as: :json
    first_read_at = record.reload.read_at
    expect(response).to have_http_status(:ok)
    expect(JSON.parse(response.body).dig("data", "notification")).to include("id" => record.id, "type" => "order_created", "title" => "Title", "message" => "Message")
    expect(record.attributes).to include("type" => "order_created", "title" => "Title", "message" => "Message")

    travel 2.minutes
    patch "/customer/notifications/#{record.id}/read", headers: headers(customer)
    expect(response).to have_http_status(:ok)
    expect(record.reload.read_at).to eq(first_read_at)
  end

  it "uses the same not-found response for foreign and missing IDs" do
    customer = user
    other = user
    foreign = notification(other, key: "legacy:foreign-id")

    patch "/customer/notifications/#{foreign.id}/read", headers: headers(customer)
    foreign_response = response.body
    expect(response).to have_http_status(:not_found)

    patch "/customer/notifications/999999999/read", headers: headers(customer)
    expect(response).to have_http_status(:not_found)
    expect(response.body).to eq(foreign_response)
  end

  it "marks only the current customer's unread notifications as read" do
    customer = user
    other = user
    own = notification(customer, key: "legacy:own-unread")
    own_read = notification(customer, key: "legacy:own-read", read_at: 1.minute.ago)
    foreign = notification(other, key: "legacy:other-unread")

    patch "/customer/notifications/read-all", params: { user_id: other.id, read_at: 1.year.ago }, headers: headers(customer), as: :json

    expect(response).to have_http_status(:ok)
    expect(JSON.parse(response.body).dig("data")).to include("updated_count" => 1, "unread_count" => 0)
    expect(own.reload.read_at).to be_present
    expect(own_read.reload.read_at).to be < Time.current
    expect(foreign.reload.read_at).to be_nil
  end
end
