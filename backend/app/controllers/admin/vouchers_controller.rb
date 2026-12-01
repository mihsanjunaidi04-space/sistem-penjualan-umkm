module Admin
  class VouchersController < ApplicationController
    before_action :require_admin!

    def index
      vouchers = Voucher.order(:code)
      render json: { success: true, data: { vouchers: vouchers.map { |voucher| serialize(voucher) } }, message: "Daftar voucher berhasil diambil." }
    end

    def show
      voucher = Voucher.find(params[:id])
      render json: { success: true, data: { voucher: serialize(voucher) }, message: "Detail voucher berhasil diambil." }
    rescue ActiveRecord::RecordNotFound
      render_error(:not_found, "VOUCHER_NOT_FOUND", "Voucher tidak ditemukan.")
    end

    def create
      voucher = Voucher.new(voucher_params)
      saved = ActiveRecord::Base.transaction do
        next false unless voucher.save

        audit!("voucher_created", voucher, voucher.attributes.slice(*AUDITED_ATTRIBUTES))
        true
      end
      return render_validation_error(voucher) unless saved

      render json: { success: true, data: { voucher: serialize(voucher) }, message: "Voucher berhasil dibuat." }, status: :created
    rescue ActiveRecord::RecordNotUnique
      render_error(:unprocessable_content, "VALIDATION_ERROR", "Data voucher tidak valid.", code: [ "has already been taken" ])
    end

    def update
      outcome = ActiveRecord::Base.transaction do
        voucher = Voucher.find(params[:id])
        next [ :invalid, voucher ] unless voucher.update(voucher_params)

        audit!("voucher_updated", voucher, voucher.saved_changes.slice(*AUDITED_ATTRIBUTES))
        [ :saved, voucher ]
      end

      if outcome.first == :invalid
        render_validation_error(outcome.last)
      else
        render json: { success: true, data: { voucher: serialize(outcome.last) }, message: "Voucher berhasil diperbarui." }
      end
    rescue ActiveRecord::RecordNotFound
      render_error(:not_found, "VOUCHER_NOT_FOUND", "Voucher tidak ditemukan.")
    rescue ActiveRecord::RecordNotUnique
      render_error(:unprocessable_content, "VALIDATION_ERROR", "Data voucher tidak valid.", code: [ "has already been taken" ])
    end

    private

    AUDITED_ATTRIBUTES = %w[code description discount_type discount_value minimum_purchase maximum_discount usage_limit per_user_limit starts_at expires_at is_active].freeze
    VOUCHER_FIELDS = %i[code description discount_type discount_value minimum_purchase maximum_discount usage_limit per_user_limit starts_at expires_at is_active].freeze

    def voucher_params
      params.permit(*VOUCHER_FIELDS)
    end

    def render_validation_error(voucher)
      render_error(:unprocessable_content, "VALIDATION_ERROR", "Data voucher tidak valid.", voucher.errors.to_hash)
    end

    def audit!(action, voucher, metadata)
      AuditLog.create!(
        user: current_user,
        action: action,
        resource_type: "Voucher",
        resource_id: voucher.id.to_s,
        ip_address: request.remote_ip,
        user_agent: request.user_agent,
        metadata: metadata.to_json
      )
    end

    def serialize(voucher)
      {
        id: voucher.id,
        code: voucher.code,
        description: voucher.description,
        discount_type: voucher.discount_type,
        discount_value: voucher.discount_value,
        minimum_purchase: voucher.minimum_purchase,
        maximum_discount: voucher.maximum_discount,
        usage_limit: voucher.usage_limit,
        per_user_limit: voucher.per_user_limit,
        starts_at: voucher.starts_at&.iso8601,
        expires_at: voucher.expires_at&.iso8601,
        is_active: voucher.is_active,
        created_at: voucher.created_at.iso8601,
        updated_at: voucher.updated_at.iso8601
      }
    end
  end
end
