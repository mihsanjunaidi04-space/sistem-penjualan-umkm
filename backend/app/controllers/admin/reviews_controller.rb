module Admin
  class ReviewsController < ApplicationController
    before_action :require_admin!

    DEFAULT_PER_PAGE = 20
    MAX_PER_PAGE = 100

    def index
      page, per_page = pagination_params
      reviews = Review.includes(:product, :order_item)
      if params[:visibility].present?
        return render_error(:unprocessable_content, "REVIEW_FILTER_INVALID", "Filter visibility tidak valid.") unless %w[visible hidden].include?(params[:visibility])

        reviews = reviews.where(is_visible: params[:visibility] == "visible")
      end
      if params[:product_id].present?
        product_id = positive_id(params[:product_id])
        return render_error(:unprocessable_content, "REVIEW_FILTER_INVALID", "Filter product_id tidak valid.") unless product_id

        reviews = reviews.where(product_id:)
      end
      total_count = reviews.count
      reviews = reviews.order(created_at: :desc, id: :desc).offset((page - 1) * per_page).limit(per_page)
      render json: {
        success: true,
        data: { reviews: reviews.map { |review| serialize_review(review) }, pagination: pagination(page, per_page, total_count) },
        message: "Daftar ulasan berhasil diambil."
      }
    rescue PaginationError => error
      render_error(:unprocessable_content, "REVIEW_PAGINATION_INVALID", error.message)
    end

    def update
      permitted = params.permit(:is_visible, :reason)
      visible = permitted[:is_visible]
      reason = permitted[:reason]
      unless [ true, false ].include?(visible) && reason.is_a?(String) && reason.strip.present? && reason.strip.length <= 2_000
        return render_error(:unprocessable_content, "VALIDATION_ERROR", "is_visible dan alasan moderasi tidak valid.")
      end

      review = ReviewService.moderate!(review_id: positive_id(params[:id]), admin: current_user, is_visible: visible, reason: reason.strip, request:)
      render json: { success: true, data: { review: serialize_review(review) }, message: "Moderasi ulasan berhasil disimpan." }
    rescue ReviewService::Error => error
      render_error(error.status, error.code, error.message)
    rescue ActiveRecord::RecordInvalid => error
      render_error(:unprocessable_content, "VALIDATION_ERROR", "Moderasi ulasan tidak valid.", error.record.errors.to_hash)
    end

    private

    class PaginationError < StandardError; end

    def pagination_params
      page = positive_id(params[:page]) || (params[:page].nil? ? 1 : nil)
      per_page = positive_id(params[:per_page]) || (params[:per_page].nil? ? DEFAULT_PER_PAGE : nil)
      raise PaginationError, "Parameter pagination tidak valid." unless page && per_page && per_page <= MAX_PER_PAGE

      [ page, per_page ]
    end

    def positive_id(value)
      return unless value.is_a?(String) && value.match?(/\A[1-9]\d*\z/)

      value.to_i
    end

    def pagination(page, per_page, total_count)
      { page:, per_page:, total_count:, total_pages: (total_count.to_f / per_page).ceil }
    end

    def serialize_review(review)
      {
        id: review.id,
        product: { id: review.product_id, name: review.order_item.product_name_snapshot, sku: review.order_item.sku_snapshot },
        rating: review.rating,
        comment: review.comment,
        is_visible: review.is_visible,
        created_at: review.created_at.iso8601,
        updated_at: review.updated_at.iso8601
      }
    end
  end
end
