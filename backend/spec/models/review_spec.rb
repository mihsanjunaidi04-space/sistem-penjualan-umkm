require "rails_helper"

RSpec.describe Review, type: :model do
  it "enforces integer rating 1 through 5 and the order item's owner/product relationship" do
    owner = User.create!(name: "Review Model", email: "review-model-#{SecureRandom.hex(4)}@example.com", password: "password123", role: "customer")
    other = User.create!(name: "Review Other", email: "review-other-#{SecureRandom.hex(4)}@example.com", password: "password123", role: "customer")
    category = Category.create!(name: "Review Model #{SecureRandom.hex(3)}", slug: "review-model-#{SecureRandom.hex(4)}")
    product = Product.create!(category:, name: "Review Model Product", slug: "review-model-product-#{SecureRandom.hex(4)}", sku: "RM-#{SecureRandom.hex(4)}", price: 100, stock_on_hand: 1, reserved_stock: 0)
    shipping = ShippingMethod.create!(name: "Review Model Ship #{SecureRandom.hex(3)}", estimated_days: 1, cost: 0, is_active: true)
    order = Order.create!(order_number: "RM-#{SecureRandom.hex(4)}", user: owner, shipping_method: shipping, status: "completed", payment_deadline_at: 12.hours.from_now, completed_at: Time.current)
    item = OrderItem.create!(order:, product:, product_name_snapshot: product.name, sku_snapshot: product.sku, unit_price: 100, quantity: 1, subtotal: 100)

    expect(described_class.new(user: owner, product:, order_item: item, rating: 1)).to be_valid
    expect(described_class.new(user: owner, product:, order_item: item, rating: 5)).to be_valid
    expect(described_class.new(user: owner, product:, order_item: item, rating: 1.5)).not_to be_valid
    expect(described_class.new(user: owner, product:, order_item: item, rating: 6)).not_to be_valid
    expect(described_class.new(user: other, product:, order_item: item, rating: 4)).not_to be_valid
    other_product = Product.create!(category:, name: "Other", slug: "other-#{SecureRandom.hex(4)}", sku: "RO-#{SecureRandom.hex(4)}", price: 100, stock_on_hand: 1, reserved_stock: 0)
    expect(described_class.new(user: owner, product: other_product, order_item: item, rating: 4)).not_to be_valid
    expect(described_class.new(user: owner, product:, order_item: item, rating: 4, comment: "x" * 2_001)).not_to be_valid
  end
end
