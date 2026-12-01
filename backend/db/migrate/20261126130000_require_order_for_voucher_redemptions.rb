class RequireOrderForVoucherRedemptions < ActiveRecord::Migration[8.1]
  def up
    orphan_count = select_value("SELECT COUNT(*) FROM voucher_redemptions WHERE order_id IS NULL").to_i
    if orphan_count.positive?
      raise ActiveRecord::MigrationError,
        "Cannot require voucher_redemptions.order_id: #{orphan_count} redemption(s) have no order. Reconcile records explicitly before retrying."
    end

    missing_order_count = select_value("SELECT COUNT(*) FROM voucher_redemptions vr LEFT JOIN orders o ON o.id = vr.order_id WHERE o.id IS NULL").to_i
    owner_mismatch_count = select_value("SELECT COUNT(*) FROM voucher_redemptions vr INNER JOIN orders o ON o.id = vr.order_id WHERE vr.user_id != o.user_id").to_i
    if missing_order_count.positive? || owner_mismatch_count.positive?
      raise ActiveRecord::MigrationError,
        "Cannot require valid voucher redemption ownership: missing_order=#{missing_order_count}, owner_mismatch=#{owner_mismatch_count}. Reconcile records explicitly before retrying."
    end

    change_column_null :voucher_redemptions, :order_id, false
  end

  def down
    change_column_null :voucher_redemptions, :order_id, true
  end
end
