module Customer
  class VouchersController < ApplicationController
    before_action :require_customer!

    def validate
      raw_code = params[:code]
      return render_preview_error(:bad_request, "INVALID_REQUEST", "Field code wajib diisi.") unless raw_code.is_a?(String)

      normalized_code = Voucher.normalize_code(raw_code)
      return render_preview_error(:bad_request, "INVALID_REQUEST", "Field code wajib diisi.") if normalized_code.blank?

      cart = Cart.find_by(user_id: current_user.id)
      cart_items = cart ? cart.cart_items : CartItem.none
      return render_preview_error(:unprocessable_content, "CART_EMPTY", "Tambahkan produk ke keranjang sebelum memvalidasi voucher.") unless cart_items.exists?

      cart_result = CartEligibilityService.call(cart_items:)
      unless cart_result.eligible?
        return render_preview_error(:unprocessable_content, cart_result.code, cart_result.message)
      end

      voucher = Voucher.find_by(code: normalized_code)
      result = VoucherEligibilityService.call(voucher:, user: current_user, subtotal: cart_result.subtotal)

      unless result.valid?
        return render_preview_error(:unprocessable_content, result.code, result.message)
      end

      render json: {
        success: true,
        data: {
          valid: true,
          voucher: {
            code: result.voucher.code,
            discount_type: result.voucher.discount_type,
            discount_value: result.voucher.discount_value
          },
          discount_amount: result.discount_amount
        },
        message: result.message
      }
    end

    private

  def render_error(status, code, message, details = {})
    render json: {
      success: false,
      valid: false,
      error: {
        code: code,
        message: message,
        details: details
      }
    }, status: status
  end

    def render_preview_error(status, code, message)
      render json: {
        success: false,
        valid: false,
        error: { code:, message:, details: {} }
      }, status:
    end
  end
end
