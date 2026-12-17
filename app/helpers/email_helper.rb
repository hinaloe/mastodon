# frozen_string_literal: true

module EmailHelper
  def self.included(base)
    base.extend(self)
  end

  def email_to_canonical_email(str, normalize_domain: true)
    username, domain = str.downcase.split('@', 2)
    username, = username.gsub('.', '').split('+', 2)
    domain = email_to_canonical_domain(domain) if normalize_domain

    "#{username}@#{domain}"
  end

  def email_to_canonical_email_hash(str)
    Digest::SHA2.new(256).hexdigest(email_to_canonical_email(str))
  end

  # Hashes to look up existing blocks with: blocks created before domains
  # were normalized hold the hash of the domain as it was written.
  def email_to_canonical_email_hashes(str)
    [
      email_to_canonical_email_hash(str),
      Digest::SHA2.new(256).hexdigest(email_to_canonical_email(str, normalize_domain: false)),
    ].uniq
  end

  private

  # Normalizes internationalized and otherwise equivalent spellings of a
  # domain (GHSA-w3cq-4mh9-vh4c). This runs on unvalidated sign-up input, so
  # keep a domain that is not a valid host as it is instead of raising.
  def email_to_canonical_domain(domain)
    return domain if domain.blank?

    Addressable::URI.new(host: domain).normalized_host&.downcase || domain
  rescue Addressable::URI::InvalidURIError
    domain
  end
end
