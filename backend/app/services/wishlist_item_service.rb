class WishlistItemService
  MAX_UNIQUE_CONSTRAINT_ATTEMPTS = 3

  class ProductUnavailable < StandardError; end

  def self.add(user:, product:)
    attempts = 0

    begin
      attempts += 1
      ActiveRecord::Base.transaction do
        product.reload
        product.category.reload
        raise ProductUnavailable unless product.is_active? && product.category.is_active?

        wishlist = Wishlist.find_by(user_id: user.id) || Wishlist.create!(user:)
        item = wishlist.wishlist_items.find_by(product_id: product.id)
        item ? [ item, false ] : [ wishlist.wishlist_items.create!(product:), true ]
      end
    rescue ActiveRecord::RecordNotUnique
      retry if attempts < MAX_UNIQUE_CONSTRAINT_ATTEMPTS

      existing_item = Wishlist.find_by(user_id: user.id)&.wishlist_items&.find_by(product_id: product.id)
      return [ existing_item, false ] if existing_item

      raise
    end
  end
end
