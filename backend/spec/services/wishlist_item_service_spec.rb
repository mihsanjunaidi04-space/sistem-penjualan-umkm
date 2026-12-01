require "rails_helper"

RSpec.describe WishlistItemService do
  let(:user) { User.create!(name: "Wishlist Customer", email: "wishlist-#{SecureRandom.hex(5)}@example.com", password: "password123", role: "customer") }
  let(:category) { Category.create!(name: "Wishlist Category", slug: "wishlist-#{SecureRandom.hex(5)}") }
  let(:product) do
    Product.create!(category:, name: "Wishlist Product", slug: "wishlist-product-#{SecureRandom.hex(5)}", sku: "WISH-#{SecureRandom.hex(5)}", price: 1200, stock_on_hand: 4, reserved_stock: 0)
  end

  it "creates the wishlist and item atomically" do
    item, created = described_class.add(user:, product:)

    expect(created).to be(true)
    expect(item).to be_persisted
    expect(user.wishlists.count).to eq(1)
    expect(item.wishlist.user).to eq(user)
  end

  it "returns the existing item for a duplicate add" do
    first_item, first_created = described_class.add(user:, product:)
    second_item, second_created = described_class.add(user:, product:)

    expect(first_created).to be(true)
    expect(second_created).to be(false)
    expect(second_item.id).to eq(first_item.id)
    expect(WishlistItem.where(wishlist: first_item.wishlist, product:).count).to eq(1)
  end

  it "rolls back the first wishlist when item persistence fails" do
    invalid_item = WishlistItem.new
    allow_any_instance_of(WishlistItem).to receive(:save!).and_raise(ActiveRecord::RecordInvalid.new(invalid_item))

    expect { described_class.add(user:, product:) }.to raise_error(ActiveRecord::RecordInvalid)
    expect(Wishlist.exists?(user_id: user.id)).to be(false)
    expect(WishlistItem.exists?(product_id: product.id)).to be(false)
  end
end
