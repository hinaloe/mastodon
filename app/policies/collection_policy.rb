# frozen_string_literal: true

class CollectionPolicy < ApplicationPolicy
  def index?
    true
  end

  def show?
    return false if owner.suspended?

    current_account.nil? || !(owner.blocking?(current_account) || owner.domain_blocking?(current_account.domain))
  end

  private

  def owner
    record.account
  end
end
