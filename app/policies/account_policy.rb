# frozen_string_literal: true

class AccountPolicy < ApplicationPolicy
  def index?
    staff?
  end

  def show?
    staff?
  end

  def warn?
    staff? && !record.user&.staff?
  end

  def suspend?
    staff? && !record.user&.staff? && !record.instance_actor?
  end

  def destroy?
    record.suspended_temporarily? && admin?
  end

  def unsuspend?
    staff? && record.suspension_origin_local?
  end

  def sensitive?
    staff? && !record.user&.staff?
  end

  def unsensitive?
    staff?
  end

  def silence?
    staff? && !record.user&.staff?
  end

  def unsilence?
    staff?
  end

  def redownload?
    admin?
  end

  def remove_avatar?
    staff?
  end

  def remove_header?
    staff?
  end

  def subscribe?
    admin?
  end

  def unsubscribe?
    admin?
  end

  def memorialize?
    admin? && !record.user&.admin? && !record.instance_actor?
  end

  def unblock_email?
    staff?
  end

  def review?
    staff?
  end

  # Whether `current_account` may feature `record` in their collections
  # (FEP-7aa9)
  def feature?
    record.featureable_by?(current_account) &&
      !current_account.blocking?(record) &&
      !record.blocking?(current_account) &&
      !record.domain_blocking?(current_account.domain)
  end

  def index_collections?
    current_account.nil? || !(record.blocking?(current_account) || record.domain_blocking?(current_account.domain))
  end

  def index_featured_in_collections?
    current_account.present? && current_account.id == record.id
  end
end
