require "rails_helper"

RSpec.describe ReviewRateLimiter do
  let(:user_id) { 90_001 }
  let(:other_user_id) { 90_002 }

  before do
    AuthRateLimitCounter.delete_all
  end

  it "creates a counter when none exists and increments below the limit" do
    expect { described_class.consume!(user_id: user_id) }.to change(AuthRateLimitCounter, :count).by(1)
    expect(AuthRateLimitCounter.last.count).to eq(1)

    3.times { described_class.consume!(user_id: user_id) }
    expect(AuthRateLimitCounter.last.count).to eq(4)
  end

  it "allows the request that reaches the limit and blocks subsequent requests" do
    described_class::LIMIT.times { described_class.consume!(user_id: user_id) }

    expect { described_class.consume!(user_id: user_id) }.to raise_error(ReviewRateLimiter::LimitExceeded) do |error|
      expect(error.retry_after).to be_between(1, described_class::WINDOW.to_i)
    end
  end

  it "resets an expired counter window" do
    described_class::LIMIT.times { described_class.consume!(user_id: user_id) }
    AuthRateLimitCounter.update_all(expires_at: 1.minute.ago)

    expect { described_class.consume!(user_id: user_id) }.not_to raise_error
    expect(AuthRateLimitCounter.last.count).to eq(1)
  end

  it "isolates rate limits between different users" do
    described_class::LIMIT.times { described_class.consume!(user_id: user_id) }

    expect { described_class.consume!(user_id: other_user_id) }.not_to raise_error
    expect { described_class.consume!(user_id: user_id) }.to raise_error(ReviewRateLimiter::LimitExceeded)
  end

  it "serializes concurrent requests for the same user without lost updates" do
    errors = []
    mutex = Mutex.new
    barrier = Queue.new
    total_threads = 8

    threads = Array.new(total_threads) do
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          barrier.pop
          begin
            described_class.consume!(user_id: user_id)
          rescue ReviewRateLimiter::LimitExceeded => error
            mutex.synchronize { errors << error }
          end
        end
      end
    end

    total_threads.times { barrier.push(true) }
    threads.each(&:join)

    expect(AuthRateLimitCounter.where("key LIKE ?", "review-create:%").sum(:count)).to eq(described_class::LIMIT)
    expect(errors.length).to eq(total_threads - described_class::LIMIT)
  end

  it "fails closed with Unavailable on database errors" do
    allow(AuthRateLimitCounter).to receive(:where).and_raise(ActiveRecord::StatementInvalid, "db down")

    expect { described_class.consume!(user_id: user_id) }.to raise_error(ReviewRateLimiter::Unavailable)
  end
end
