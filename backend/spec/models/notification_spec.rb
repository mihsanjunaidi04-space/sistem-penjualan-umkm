require "rails_helper"

RSpec.describe Notification do
  let(:user) { User.create!(name: "Notification Customer", email: "notification-#{SecureRandom.hex(5)}@example.com", password: "password123", role: "customer") }

  it "allows every contract event type and requires a bounded event key" do
    Notification::TYPES.each_with_index do |type, index|
      notification = described_class.new(user:, type:, title: "Title", message: "Message", event_key: "v1:#{type}:#{index}")
      expect(notification).to be_valid
    end

    expect(described_class.new(user:, type: "unknown_event", title: "Title", message: "Message", event_key: "unknown")).not_to be_valid
    expect(described_class.new(user:, type: "order_created", title: "Title", message: "Message", event_key: "x" * 181)).not_to be_valid
  end
end
