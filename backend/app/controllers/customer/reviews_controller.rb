module Customer
  class ReviewsController < ApplicationController
    before_action :require_customer!

    DEFAULT_PER_PAGE = 20
    MAX_PER_PAGE = 100

    def eligible
      page, per_page = pagination_params
      items = ReviewService.eligible_order_items(user: current_user)
      total_count = items.count
      items = items.offset((page - 1) * per_page).limit(per_page)
      render json: {
        success: true,
        data: {
          items: items.map { |item| serialize_eligible_item(item) },
          pagination: pagination(page, per_page, total_count)
        },
        message: "Item pesanan yang dapat diulas berhasil diambil."
      }
    rescue PaginationError => error
      render_error(:unprocessable_content, "REVIEW_PAGINATION_INVALID", error.message)
    end

    def index
      page, per_page = pagination_params
      reviews = current_user.reviews.includes(:product, :order_item).order(created_at: :desc, id: :desc)
      total_count = reviews.count
      reviews = reviews.offset((page - 1) * per_page).limit(per_page)
      render json: {
        success: true,
        data: {
          reviews: reviews.map { |review| serialize_customer_review(review) },
          pagination: pagination(page, per_page, total_count)
        },
        message: "Ulasan saya berhasil diambil."
      }
    rescue PaginationError => error
      render_error(:unprocessable_content, "REVIEW_PAGINATION_INVALID", error.message)
    end

    def create
      rating, comment = review_attributes
      return render_error(:bad_request, "INVALID_REQUEST", "Rating harus berupa bilangan bulat dan komentar berupa teks.") unless rating.is_a?(Integer) && (comment.nil? || comment.is_a?(String))

      review = ReviewService.create!(user: current_user, order_item_id: positive_id(params[:order_item_id]), rating:, comment: normalized_comment(comment))
      render json: { success: true, data: { review: serialize_customer_review(review) }, message: "Ulasan berhasil dibuat." }, status: :created
    rescue ReviewService::Error => error
      render_error(error.status, error.code, error.message)
    rescue ReviewRateLimiter::LimitExceeded => error
      response.set_header("Retry-After", error.retry_after.to_s)
      render_error(:too_many_requests, "REVIEW_RATE_LIMITED", "Batas pembuatan ulasan 5 per jam tercapai.")
    rescue ReviewRateLimiter::Unavailable
      render_error(:service_unavailable, "REVIEW_RATE_LIMIT_UNAVAILABLE", "Ulasan sementara tidak dapat dibuat. Silakan coba lagi.")
    rescue ActiveRecord::RecordInvalid => error
      render_error(:unprocessable_content, "VALIDATION_ERROR", "Data ulasan tidak valid.", error.record.errors.to_hash)
    end

    def update
      rating, comment = review_attributes
      return render_error(:bad_request, "INVALID_REQUEST", "Rating harus berupa bilangan bulat dan komentar berupa teks.") unless rating.is_a?(Integer) && (comment.nil? || comment.is_a?(String))

      review = ReviewService.update!(user: current_user, review_id: positive_id(params[:id]), rating:, comment: normalized_comment(comment))
      render json: { success: true, data: { review: serialize_customer_review(review) }, message: "Ulasan berhasil diperbarui." }
    rescue ReviewService::Error => error
      render_error(error.status, error.code, error.message)
    rescue ActiveRecord::RecordInvalid => error
      render_error(:unprocessable_content, "VALIDATION_ERROR", "Data ulasan tidak valid.", error.record.errors.to_hash)
    end

    private

    class PaginationError < StandardError; end

    def review_attributes
      raw_comment = params[:comment]
      permitted = params.permit(:rating, :comment)
      comment = raw_comment.nil? || raw_comment.is_a?(String) ? permitted[:comment] : raw_comment
      [ params[:rating], comment ]
    end

    def normalized_comment(comment)
      comment&.strip.presence
    end

    def positive_id(value)
      return unless value.is_a?(String) && value.match?(/\A[1-9]\d*\z/)

      value.to_i
    end

    def pagination_params
      page = parse_positive(params[:page], 1)
      per_page = parse_positive(params[:per_page], DEFAULT_PER_PAGE)
      raise PaginationError, "Parameter pagination tidak valid." unless page && per_page && per_page <= MAX_PER_PAGE

      [ page, per_page ]
    end

    def parse_positive(value, default)
      return default if value.nil?
      return unless value.is_a?(String) && value.match?(/\A[1-9]\d*\z/)

      value.to_i
    end

    def pagination(page, per_page, total_count)
      { page:, per_page:, total_count:, total_pages: (total_count.to_f / per_page).ceil }
    end

    def serialize_eligible_item(item)
      {
        order_item_id: item.id,
        order_id: item.order_id,
        order_number: item.order.order_number,
        product: { id: item.product_id, name: item.product_name_snapshot, sku: item.sku_snapshot, slug: item.product.slug },
        quantity: item.quantity,
        completed_at: item.order.completed_at&.iso8601
      }
    end

    def serialize_customer_review(review)
      {
        id: review.id,
        order_item_id: review.order_item_id,
        product: { id: review.product_id, name: review.order_item.product_name_snapshot, sku: review.order_item.sku_snapshot, slug: review.product.slug },
        rating: review.rating,
        comment: review.comment,
        is_visible: review.is_visible,
        created_at: review.created_at.iso8601,
        updated_at: review.updated_at.iso8601
      }
    end
  end
end
