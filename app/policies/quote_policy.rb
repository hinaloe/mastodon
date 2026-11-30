# frozen_string_literal: true

class QuotePolicy < ApplicationPolicy
  # Only the author of the quoted post can revoke a quote of it
  def revoke?
    record.quoted_account_id.present? && record.quoted_account_id == current_account&.id
  end
end
