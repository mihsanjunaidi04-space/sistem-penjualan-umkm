module Admin
  class InventoryMovementsController < ApplicationController
    before_action :require_admin!

    def index
      data = AdminInventoryMovementsService.call(
        page: params[:page],
        per_page: params[:per_page],
        product_id: params[:product_id],
        movement_type: params[:movement_type],
        from: params[:from],
        to: params[:to]
      )
      render json: { success: true, data:, message: "Riwayat pergerakan stok berhasil diambil." }
    rescue ReportingPeriod::Error, AdminInventoryMovementsService::Error => error
      render_error(:unprocessable_content, error.code, error.message, error.respond_to?(:details) ? error.details : {})
    end
  end
end
