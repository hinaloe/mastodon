# frozen_string_literal: true

class ActivityPub::Activity::Update < ActivityPub::Activity
  # Updates to unknown objects older than that are ignored
  OBJECT_AGE_THRESHOLD = 1.day

  def perform
    dereference_object!

    if equals_or_includes_any?(@object['type'], %w(Application Group Organization Person Service))
      update_account
    elsif supported_object_type? || converted_object_type?
      update_status
    elsif equals_or_includes_any?(@object['type'], %w(FeaturedCollection))
      update_collection
    end
  end

  private

  def update_account
    return reject_payload! if @account.uri != object_uri

    ActivityPub::ProcessAccountService.new.call(@account.username, @account.domain, @object, signed_with_known_key: true, request_id: @options[:request_id])
  end

  def update_status
    return reject_payload! if invalid_origin?(object_uri)

    @status = Status.find_by(uri: object_uri, account_id: @account.id)

    # Ignore updates for old unknown objects, since those are updates we are
    # not interested in, and do not let suspended accounts create posts
    # through updates (see GHSA-5h2f-wg8j-xqwp)
    return if @status.nil? && (@account.suspended? || object_too_old?)

    # We may be getting `Create` and `Update` out of order, or a post may have
    # been edited to mention a local account, which is the first time we hear
    # about it
    @status ||= ActivityPub::Activity::Create.new(@json, @account, **@options).perform

    return if @status.nil?

    ActivityPub::ProcessStatusUpdateService.new.call(@status, @object, request_id: @options[:request_id], activity_json: @json)
  end

  # A collection (FEP-7aa9) of the account
  def update_collection
    return reject_payload! if invalid_origin?(object_uri)

    ActivityPub::ProcessFeaturedCollectionService.new.call(@account, @object, request_id: @options[:request_id])
  end

  def object_too_old?
    @object['published'].present? && @object['published'].to_datetime < OBJECT_AGE_THRESHOLD.ago
  rescue Date::Error
    false
  end
end
