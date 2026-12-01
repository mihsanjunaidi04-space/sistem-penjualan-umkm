module Customer
  class WishlistsController < ApplicationController
    before_action :require_customer!

    def show
      wishlist = current_user.wishlists.first
      items = wishlist ? wishlist.wishlist_items.includes(product: [ :category, :product_images ]).order(:id) : WishlistItem.none

      render json: {
        success: true,
        data: { items: items.map { |item| serialize_item(item) } },
        message: "Wishlist berhasil diambil."
      }
    end

    def create_item
      product_id = normalized_product_id
      return render_error(:bad_request, "INVALID_REQUEST", "product_id harus berupa bilangan bulat positif.") unless product_id

      product = Product.includes(:category).find_by(id: product_id)
      return render_error(:not_found, "PRODUCT_NOT_FOUND", "Produk tidak ditemukan.") unless product
      item, created = WishlistItemService.add(user: current_user, product:)
      render json: {
        success: true,
        data: { item: serialize_item(item) },
        message: created ? "Produk ditambahkan ke wishlist." : "Produk sudah ada di wishlist."
      }, status: created ? :created : :ok
    rescue ActiveRecord::RecordInvalid => error
      render_error(:unprocessable_content, "VALIDATION_ERROR", "Item wishlist tidak valid.", error.record.errors.to_hash)
    rescue WishlistItemService::ProductUnavailable
      render_error(:unprocessable_content, "PRODUCT_UNAVAILABLE", "Produk tidak tersedia untuk ditambahkan.")
    end

    def destroy_item
      item = WishlistItem.joins(:wishlist).includes(product: [ :category, :product_images ])
                         .where(wishlists: { user_id: current_user.id }).find_by(id: params[:id])
      return render_error(:not_found, "WISHLIST_ITEM_NOT_FOUND", "Item wishlist tidak ditemukan.") unless item

      item.destroy!
      head :no_content
    end

    private

    def normalized_product_id
      raw_id = params[:product_id]
      return unless raw_id.is_a?(String) || raw_id.is_a?(Integer)

      value = raw_id.to_s
      return unless value.match?(/\A[1-9]\d*\z/)

      value.to_i
    end

    def serialize_item(item)
      product = item.product
      category_active = product.category.is_active?
      active = product.is_active? && category_active
      images =
        if active
          product.product_images.order(:position, :id).map do |image|
            ProductsController.serialize_image(image, request, product.slug)
          end
        else
          []
        end

      {
        id: item.id,
        created_at: item.created_at.iso8601,
        available: active && product.stock_on_hand > product.reserved_stock,
        product: {
          id: product.id,
          name: product.name,
          slug: product.slug,
          sku: product.sku,
          description: product.description,
          price: product.price,
          stock_on_hand: product.stock_on_hand,
          reserved_stock: product.reserved_stock,
          available_stock: product.stock_on_hand - product.reserved_stock,
          is_active: product.is_active?,
          category_active:,
          images:
        }
      }
    end
  end
end
