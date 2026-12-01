require "openssl"

class ReviewRateLimiter
  LIMIT = 5
  WINDOW = 1.hour

  class LimitExceeded < StandardError
    attr_reader :retry_after

    def initialize(retry_after)
      @retry_after = [ retry_after.to_i, 1 ].max
      super("Batas pembuatan review tercapai.")
    end
  end

  class Unavailable < StandardError; end

  def self.consume!(user_id:)
    now = Time.current
    key = counter_key(user_id)

    return if increment_active_or_reset_expired!(key, now)

    AuthRateLimitCounter.create_or_find_by!(key: key) do |record|
      record.count = 0
      record.window_started_at = now
      record.expires_at = now + WINDOW
    end

    return if increment_active_or_reset_expired!(key, now)

    counter = AuthRateLimitCounter.find_by(key: key)
    raise LimitExceeded, counter.expires_at - now if counter && counter.expires_at > now && counter.count >= LIMIT

    return if increment_active_or_reset_expired!(key, now)

    raise Unavailable
  rescue ActiveRecord::ActiveRecordError => error
    Rails.logger.error({ event: "reviews.rate_limit_storage_failure", error: error.class.name }.to_json)
    raise Unavailable
  end

  def self.increment_active_or_reset_expired!(key, now)
    active_updated = AuthRateLimitCounter
      .where(key: key)
      .where("expires_at > ? AND count < ?", now, LIMIT)
      .update_all([ "count = count + 1, updated_at = ?", now ])
    return true if active_updated == 1

    expired_updated = AuthRateLimitCounter
      .where(key: key)
      .where("expires_at <= ?", now)
      .update_all(count: 1, window_started_at: now, expires_at: now + WINDOW, updated_at: now)
    expired_updated == 1
  end
  private_class_method :increment_active_or_reset_expired!

  def self.counter_key(user_id)
    digest = OpenSSL::HMAC.hexdigest(OpenSSL::Digest::SHA256.new, JwtService.secret_key, user_id.to_s)
    "review-create:#{digest}"
  end
  private_class_method :counter_key
end
