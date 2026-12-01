require 'rails_helper'

RSpec.describe 'Admin vouchers API', type: :request do
  def user(role: 'customer')
    suffix = SecureRandom.hex(4)
    User.create!(name: "Voucher Admin #{suffix}", email: "voucher-admin-#{suffix}@example.com", password: 'password123', role: role)
  end

  def headers(record)
    { 'Authorization' => "Bearer #{JwtService.encode({ user_id: record.id, role: record.role })}" }
  end

  def voucher(attributes = {})
    Voucher.create!({ code: "SAVE#{SecureRandom.hex(3)}", discount_type: 'fixed', discount_value: 5_000 }.merge(attributes))
  end

  it 'allows admins to list active and inactive vouchers and read a detail' do
    admin = user(role: 'admin')
    active = voucher(code: 'ACTIVE')
    inactive = voucher(code: 'INACTIVE', is_active: false)

    get '/admin/vouchers', headers: headers(admin)

    expect(response).to have_http_status(:ok)
    records = JSON.parse(response.body).dig('data', 'vouchers')
    expect(records.length).to eq(Voucher.count)
    expect(records.pluck('id')).to include(active.id, inactive.id)
    expect(records.first.keys).to include('description', 'minimum_purchase', 'maximum_discount', 'is_active')
    expect(records.first).not_to have_key('voucher_redemptions')

    get "/admin/vouchers/#{active.id}", headers: headers(admin)
    expect(response).to have_http_status(:ok)
    expect(JSON.parse(response.body).dig('data', 'voucher', 'id')).to eq(active.id)
  end

  it 'creates and updates allowlisted fields with normalized codes and audit logs' do
    admin = user(role: 'admin')

    post '/admin/vouchers', params: {
      code: '  hemat20 ', description: 'Promo pelanggan', discount_type: 'percentage', discount_value: 20,
      minimum_purchase: 10_000, maximum_discount: 5_000, usage_limit: 20, per_user_limit: 2,
      starts_at: '2026-01-01T00:00:00Z', expires_at: '2027-01-01T00:00:00Z', is_active: true,
      id: 987_654, user_id: 987_654, status: 'used', created_at: 10.years.ago.iso8601
    }, headers: headers(admin), as: :json

    expect(response).to have_http_status(:created)
    created_json = JSON.parse(response.body).dig('data', 'voucher')
    created = Voucher.find(created_json.fetch('id'))
    expect(created).to have_attributes(code: 'HEMAT20', discount_type: 'percentage', discount_value: 20, minimum_purchase: 10_000, maximum_discount: 5_000, usage_limit: 20, per_user_limit: 2, is_active: true)
    expect(created.created_at).to be_within(1.second).of(Time.current)
    expect(created_json.keys).to match_array(%w[id code description discount_type discount_value minimum_purchase maximum_discount usage_limit per_user_limit starts_at expires_at is_active created_at updated_at])
    expect(AuditLog.where(user: admin, action: 'voucher_created', resource_type: 'Voucher', resource_id: created.id.to_s)).to exist

    patch "/admin/vouchers/#{created.id}", params: { code: ' promo20 ', is_active: false, status: 'used', id: 999_999 }, headers: headers(admin), as: :json
    expect(response).to have_http_status(:ok)
    expect(created.reload).to have_attributes(code: 'PROMO20', is_active: false)
    expect(created).not_to respond_to(:status)
    expect(AuditLog.where(user: admin, action: 'voucher_updated', resource_id: created.id.to_s)).to exist
  end

  it 'requires admin authorization for list, detail, create, and update' do
    customer = user
    target = voucher
    endpoints = [
      [ :get, '/admin/vouchers', nil ],
      [ :get, "/admin/vouchers/#{target.id}", nil ],
      [ :post, '/admin/vouchers', { code: 'DENIED', discount_type: 'fixed', discount_value: 1 } ],
      [ :patch, "/admin/vouchers/#{target.id}", { is_active: false } ]
    ]

    endpoints.each do |method, path, body|
      public_send(method, path, params: body, headers: headers(customer), as: :json)
      expect(response).to have_http_status(:forbidden)
      public_send(method, path, params: body, as: :json)
      expect(response).to have_http_status(:unauthorized)
    end

    expect(target.reload.is_active).to be(true)
  end

  it 'rejects missing records and invalid, duplicate-normalized, or unsupported voucher values' do
    admin = user(role: 'admin')
    voucher(code: 'UNIQUE')

    get '/admin/vouchers/999999', headers: headers(admin)
    expect(response).to have_http_status(:not_found)
    expect(JSON.parse(response.body).dig('error', 'code')).to eq('VOUCHER_NOT_FOUND')

    [
      { code: ' unique ', discount_type: 'fixed', discount_value: 1 },
      { code: 'ZERO', discount_type: 'fixed', discount_value: 0 },
      { code: 'PERCENT', discount_type: 'percentage', discount_value: 101 },
      { code: 'NEGATIVE', discount_type: 'fixed', discount_value: 1, usage_limit: -1 },
      { code: 'BADTYPE', discount_type: 'cash', discount_value: 1 }
    ].each do |attributes|
      post '/admin/vouchers', params: attributes, headers: headers(admin), as: :json
      expect(response).to have_http_status(:unprocessable_content)
      expect(JSON.parse(response.body).dig('error', 'code')).to eq('VALIDATION_ERROR')
    end
  end

  it 'does not expose a hard-delete path' do
    admin = user(role: 'admin')
    target = voucher

    delete "/admin/vouchers/#{target.id}", headers: headers(admin)

    expect(response).to have_http_status(:not_found)
    expect(Voucher.exists?(target.id)).to be(true)
  end

  it 'rolls back voucher changes when AuditLog creation fails' do
    admin = user(role: 'admin')
    target = voucher(code: 'AUDIT')
    allow(AuditLog).to receive(:create!).and_raise(ActiveRecord::StatementInvalid, 'audit write failed')

    expect do
      post '/admin/vouchers', params: { code: 'ROLLBACK', discount_type: 'fixed', discount_value: 100 }, headers: headers(admin), as: :json
    end.to raise_error(ActiveRecord::StatementInvalid, 'audit write failed')
    expect(Voucher.find_by(code: 'ROLLBACK')).to be_nil

    expect do
      patch "/admin/vouchers/#{target.id}", params: { is_active: false }, headers: headers(admin), as: :json
    end.to raise_error(ActiveRecord::StatementInvalid, 'audit write failed')
    expect(target.reload.is_active).to be(true)
  end
end
