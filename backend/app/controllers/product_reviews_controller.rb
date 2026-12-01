class ProductReviewsController < ApplicationController
  DEFAULT_PER_PAGE = 20
  MAX_PER_PAGE = 100

  def index
    product = Product.joins(:category).where(is_active: true, categories: { is_active: true }).find_by(slug: params[:slug])
    return render_error(:not_found, "PRODUCT_NOT_FOUND", "Produk tidak ditemukan.") unless product

    page, per_page = pagination_params
    reviews = Review.where(product_id: product.id, is_visible: true).order(created_at: :desc, id: :desc)
    total_count = Review.where(product_id: product.id, is_visible: true).count
    public_reviews = reviews.offset((page - 1) * per_page).limit(per_page)

    render json: {
      success: true,
      data: {
        product: { slug: product.slug, rating_average: public_average(product.id), rating_count: total_count },
        reviews: public_reviews.map { |review| serialize_public_review(review) },
        pagination: { page:, per_page:, total_count:, total_pages: (total_count.to_f / per_page).ceil }
      },
      message: "Ulasan produk berhasil diambil."
    }
  rescue PaginationError => error
    render_error(:unprocessable_content, "REVIEW_PAGINATION_INVALID", error.message)
  end

  private

  class PaginationError < StandardError; end

  def pagination_params
    page = positive_integer_param(params[:page], 1)
    per_page = positive_integer_param(params[:per_page], DEFAULT_PER_PAGE)
    raise PaginationError, "Parameter pagination tidak valid." unless page && per_page && per_page <= MAX_PER_PAGE

    [ page, per_page ]
  end

  def positive_integer_param(value, default)
    return default if value.nil?
    return unless value.is_a?(String) && value.match?(/\A[1-9]\d*\z/)

    value.to_i
  end

  def public_average(product_id)
    value = Review.where(product_id:, is_visible: true).average(:rating)
    value ? value.to_f.round(2) : 0.0
  end

  def serialize_public_review(review)
    {
      id: review.id,
      rating: review.rating,
      comment: review.comment,
      created_at: review.created_at.iso8601,
      verified_purchase: true,
      author_label: "Pembeli terverifikasi"
    }
  end
end
