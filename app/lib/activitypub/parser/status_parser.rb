# frozen_string_literal: true

class ActivityPub::Parser::StatusParser
  include FormattingHelper
  include JsonLdHelper

  NORMALIZED_LOCALE_NAMES = LanguagesHelper::SUPPORTED_LOCALES.keys.index_by(&:downcase).freeze

  # @param [Hash] json
  # @param [Hash] magic_values
  # @option magic_values [String] :followers_collection
  # @option magic_values [String] :following_collection
  # @option magic_values [String] :actor_uri
  def initialize(json, magic_values = {})
    @json         = json
    @object       = json['object'] || json
    @magic_values = magic_values
  end

  def uri
    id = @object['id']

    if id&.start_with?('bear:')
      Addressable::URI.parse(id).query_values['u']
    else
      id
    end
  rescue Addressable::URI::InvalidURIError
    id
  end

  def url
    return if @object['url'].blank?

    url = url_to_href(@object['url'], 'text/html')
    url unless unsupported_uri_scheme?(url)
  end

  def text
    if @object['content'].present?
      @object['content']
    elsif content_language_map?
      @object['contentMap'].values.first
    end
  end

  # Text to store, which for converted object types (articles, pages…) is
  # built from their title, summary and link. The summary is HTML.
  def processed_text
    return text || '' unless converted_object_type?

    [
      title.presence && "<h2>#{title}</h2>",
      spoiler_text.presence,
      linkify(url || uri),
    ].compact.join("\n\n")
  end

  def processed_spoiler_text
    return '' if converted_object_type?

    spoiler_text || ''
  end

  def converted_object_type?
    equals_or_includes_any?(@object['type'], ActivityPub::Activity::CONVERTED_TYPES)
  end

  def spoiler_text
    if @object['summary'].present?
      @object['summary']
    elsif summary_language_map?
      @object['summaryMap'].values.first
    end
  end

  def title
    if @object['name'].present?
      @object['name']
    elsif name_language_map?
      @object['nameMap'].values.first
    end
  end

  def created_at
    datetime = @object['published']&.to_datetime
    datetime if datetime.present? && (0..9999).cover?(datetime.year)
  rescue ArgumentError
    nil
  end

  def edited_at
    @object['updated']&.to_datetime
  rescue ArgumentError
    nil
  end

  def reply
    @object['inReplyTo'].present?
  end

  def sensitive
    @object['sensitive']
  end

  def visibility
    if audience_to.any? { |to| ActivityPub::TagManager.instance.public_collection?(to) }
      :public
    elsif audience_cc.any? { |cc| ActivityPub::TagManager.instance.public_collection?(cc) }
      :unlisted
    elsif audience_to.include?(@magic_values[:followers_collection])
      :private
    else
      :direct
    end
  end

  # Number of favourites and boosts as counted by the origin server
  # (Mastodon 4.3 and later), to show the same numbers as there
  def favourites_count
    total_items(@object['likes'])
  end

  def reblogs_count
    total_items(@object['shares'])
  end

  # Newer servers send regional codes such as zh-TW or pt-BR, and do not
  # always use the same case. This version only knows base languages, so
  # fall back to them, as language filters would otherwise hide those posts.
  def language
    lang = raw_language_code
    return if lang.blank?

    NORMALIZED_LOCALE_NAMES.fetch(lang.downcase.to_sym) do
      NORMALIZED_LOCALE_NAMES.fetch(lang.split(/[-_]/).first.to_s.downcase.to_sym, lang)
    end.to_s
  end

  def raw_language_code
    if content_language_map?
      @object['contentMap'].keys.first
    elsif name_language_map?
      @object['nameMap'].keys.first
    elsif summary_language_map?
      @object['summaryMap'].keys.first
    end
  end

  QUOTE_KEYS = %w(quote _misskey_quote quoteUrl quoteUri).freeze

  def quote?
    QUOTE_KEYS.any? { |key| @object[key].present? }
  end

  def deleted_quote?
    @object['quote'].is_a?(Hash) && @object['quote']['type'] == 'Tombstone'
  end

  def quote_uri
    QUOTE_KEYS.filter_map do |key|
      string_uri(as_array(@object[key]).first)
    end.first
  end

  # Quotes using other properties than the FEP-044f one
  def legacy_quote?
    !@object.key?('quote')
  end

  # The inlined quote; out of the attributes we support, only
  # `https://w3id.org/fep/044f#quote` explicitly supports inlined objects
  def quoted_object
    as_array(@object['quote']).first
  end

  def quote_approval_uri
    string_uri(as_array(@object['quoteAuthorization']).first)
  end

  # Who may quote the post (FEP-044f), as a bitmap of
  # `InteractionPolicy::POLICY_FLAGS`, automatic approval in the upper 16
  # bits, as upstream. Posts without a policy cannot be quoted.
  def quote_policy
    flags = 0
    policy = @object['interactionPolicy']
    policy = policy['canQuote'] if policy.is_a?(Hash)
    return flags unless policy.is_a?(Hash)

    flags |= quote_subpolicy(policy['automaticApproval'])
    flags <<= 16
    flags |= quote_subpolicy(policy['manualApproval'])

    flags
  end

  private

  def quote_subpolicy(subpolicy)
    flags = 0

    allowed_actors = as_array(subpolicy).filter_map { |actor| string_uri(actor) }
    allowed_actors.uniq!

    flags |= InteractionPolicy::POLICY_FLAGS[:public] if allowed_actors.delete('as:Public') || allowed_actors.delete('Public') || allowed_actors.delete('https://www.w3.org/ns/activitystreams#Public')
    flags |= InteractionPolicy::POLICY_FLAGS[:followers] if @magic_values[:followers_collection].present? && allowed_actors.delete(@magic_values[:followers_collection])
    flags |= InteractionPolicy::POLICY_FLAGS[:following] if @magic_values[:following_collection].present? && allowed_actors.delete(@magic_values[:following_collection])

    # Remove the special-meaning actor URI
    allowed_actors.delete(@magic_values[:actor_uri]) if @magic_values[:actor_uri].present?

    # Any unrecognized actor is marked as unsupported
    flags |= InteractionPolicy::POLICY_FLAGS[:unsupported_policy] unless allowed_actors.empty?

    flags
  end

  # Like `value_or_id`, but ignoring anything else than a string
  def string_uri(value)
    value = value['id'] if value.is_a?(Hash)
    value if value.is_a?(String)
  end

  def audience_to
    as_array(@object['to'] || @json['to']).map { |x| value_or_id(x) }
  end

  def audience_cc
    as_array(@object['cc'] || @json['cc']).map { |x| value_or_id(x) }
  end

  def summary_language_map?
    @object['summaryMap'].is_a?(Hash) && !@object['summaryMap'].empty?
  end

  def content_language_map?
    @object['contentMap'].is_a?(Hash) && !@object['contentMap'].empty?
  end

  def name_language_map?
    @object['nameMap'].is_a?(Hash) && !@object['nameMap'].empty?
  end

  def total_items(collection)
    collection['totalItems'] if collection.is_a?(Hash) && collection['totalItems'].is_a?(Integer)
  end
end
