require "json"

module Customer
  class NotificationsController < ApplicationController
    before_action :require_customer!

    DEFAULT_PER_PAGE = 20
    MAX_PER_PAGE = 100
    MAX_PAGE = 2_147_483_647
    STATUSES = %w[all read unread].freeze

    def index
      page, per_page = pagination_params
      status = status_param
      notifications = current_user.notifications
      unread_count = notifications.where(read_at: nil).count
      filtered = case status
      when "read" then notifications.where.not(read_at: nil)
      when "unread" then notifications.where(read_at: nil)
      else notifications
      end
      total_count = filtered.count
      records = filtered.order(created_at: :desc, id: :desc).offset((page - 1) * per_page).limit(per_page).to_a
      owned_order_ids = owned_order_ids_for(records)

      render json: {
        success: true,
        data: {
          notifications: records.map { |notification| serialize_notification(notification, owned_order_ids:) },
          unread_count: unread_count,
          pagination: pagination(page, per_page, total_count)
        },
        message: "Notifikasi berhasil diambil."
      }
    rescue PaginationError => error
      render_error(:unprocessable_content, "NOTIFICATION_PAGINATION_INVALID", error.message)
    rescue StatusError => error
      render_error(:unprocessable_content, "NOTIFICATION_STATUS_INVALID", error.message)
    end

    def mark_read
      notification = current_user.notifications.find_by(id: params[:id])
      return notification_not_found unless notification

      now = Time.current
      current_user.notifications.where(id: notification.id, read_at: nil).update_all(read_at: now, updated_at: now)
      notification.reload
      render json: {
        success: true,
        data: { notification: serialize_notification(notification, owned_order_ids: owned_order_ids_for([ notification ])) },
        message: "Notifikasi ditandai telah dibaca."
      }
    end

    def mark_all_read
      now = Time.current
      updated_count = current_user.notifications.where(read_at: nil).update_all(read_at: now, updated_at: now)
      unread_count = current_user.notifications.where(read_at: nil).count
      render json: {
        success: true,
        data: { updated_count: updated_count, unread_count: unread_count },
        message: "Semua notifikasi ditandai telah dibaca."
      }
    end

    private

    class PaginationError < StandardError; end
    class StatusError < StandardError; end

    def pagination_params
      page = parse_positive(params[:page], 1)
      per_page = parse_positive(params[:per_page], DEFAULT_PER_PAGE)
      raise PaginationError, "Parameter page/per_page tidak valid." unless page && per_page && page <= MAX_PAGE && per_page <= MAX_PER_PAGE

      [ page, per_page ]
    end

    def parse_positive(value, default)
      return default if value.nil?
      return unless value.is_a?(String) && value.match?(/\A[1-9]\d*\z/)

      value.to_i
    end

    def status_param
      status = params[:status]
      status = "all" if status.nil?
      raise StatusError, "Parameter status tidak valid." unless status.is_a?(String) && STATUSES.include?(status)

      status
    end

    def pagination(page, per_page, total_count)
      { page:, per_page:, total_count:, total_pages: (total_count.to_f / per_page).ceil }
    end

    def notification_not_found
      render_error(:not_found, "NOTIFICATION_NOT_FOUND", "Notifikasi tidak ditemukan.")
    end

    def safe_order_id(notification)
      parsed = JSON.parse(notification.data.to_s)
      value = parsed.is_a?(Hash) ? parsed["order_id"] : nil
      return unless value.is_a?(Integer) || (value.is_a?(String) && value.match?(/\A[1-9]\d*\z/))

      value.to_i
    rescue JSON::ParserError
      nil
    end

    def owned_order_ids_for(notifications)
      order_ids = notifications.filter_map { |notification| safe_order_id(notification) }.uniq
      return [] if order_ids.empty?

      current_user.orders.where(id: order_ids).pluck(:id)
    end

    def serialize_notification(notification, owned_order_ids:)
      order_id = safe_order_id(notification)
      safe_data = order_id && owned_order_ids.include?(order_id) ? { order_id: order_id } : {}
      {
        id: notification.id,
        type: notification.type,
        title: notification.title,
        message: notification.message,
        data: safe_data,
        read_at: notification.read_at&.iso8601,
        created_at: notification.created_at.iso8601
      }
    end
  end
end
