# frozen_string_literal: true

# Parses and checks an RFC 9421 (HTTP Message Signatures) signature on an
# incoming request. Backported from SignedRequest::HttpMessageSignature in
# Mastodon 5.0; SignatureVerification selects it when the request carries a
# Signature-Input header, and keeps using draft-cavage signatures otherwise.
class HttpMessageSignature
  SignatureVerificationError = SignatureVerification::SignatureVerificationError

  class MalformedHeaderError < SignatureVerificationError; end

  REQUIRED_PARAMETERS = %w(keyid created).freeze
  REQUIRED_COMPONENTS = %w(@method @target-uri).freeze
  SUPPORTED_ALGORITHM = 'rsa-v1_5-sha256'

  def self.signed?(request)
    request.headers['Signature-Input'].present?
  end

  def initialize(request)
    @request   = request
    @signature = Linzer::Signature.build({
      'signature-input' => request.headers['Signature-Input'],
      'signature' => request.headers['Signature'],
    })
    @message = Linzer::Message.new(request.rack_request)

    raise SignatureVerificationError, 'Error parsing signature parameters: covered components must be strings' unless components.all?(String)
  rescue SignatureVerificationError
    raise
  rescue => e
    # linzer raises more than Linzer::Error on malformed structured fields
    # (e.g. NoMethodError for a Signature value that is not a byte sequence)
    raise SignatureVerificationError, "Error parsing signature parameters: #{e.message}"
  end

  def key_id
    key_id = @signature.parameters['keyid']
    key_id if key_id.is_a?(String)
  end

  def missing_signature_parameters
    REQUIRED_PARAMETERS if key_id.blank? || !@signature.parameters['created'].is_a?(Integer)
  end

  # HTTP Message Signatures need not name the algorithm, as it follows from
  # the key. Keys are RSA and verified with RSASSA-PKCS1-v1_5 using SHA-256,
  # so reject a signature that names anything else rather than ignore it.
  def algorithm_supported?
    algorithm = @signature.parameters['alg']
    algorithm.nil? || algorithm == SUPPORTED_ALGORITHM
  end

  def created_time
    Time.at(@signature.parameters['created']).utc
  end

  def expires_time
    expires = @signature.parameters['expires']
    return if expires.nil?
    raise SignatureVerificationError, 'Invalid expires parameter' unless expires.is_a?(Integer)

    Time.at(expires).utc
  end

  # linzer rejects a signature past its expires parameter without any clock
  # skew margin, so check it up front rather than after a key refresh
  def expired?
    expires_time.present? && expires_time <= Time.now.utc
  end

  def verify_signature_strength!
    raise SignatureVerificationError, 'Mastodon requires the @method and @target-uri derived components to be signed' unless REQUIRED_COMPONENTS.all? { |component| components.include?(component) }
    raise SignatureVerificationError, 'Mastodon requires the Content-Digest header to be signed when doing a POST request' if (@request.post? || request_body.present?) && !signed_headers.include?('content-digest')
  end

  def verify_body_digest!
    return unless signed_headers.include?('content-digest')
    raise SignatureVerificationError, 'Content-Digest header missing' if @request.headers['Content-Digest'].blank?

    digests = Starry.parse_dictionary(@request.headers['Content-Digest'])
    raise SignatureVerificationError, "Mastodon only supports SHA-256 in Content-Digest header. Offered algorithms: #{digests.keys.join(', ')}" unless digests.key?('sha-256')

    digest = digests['sha-256'].value
    raise MalformedHeaderError, 'Content-Digest could not be parsed. Its SHA-256 value is not a byte sequence or string.' unless digest.is_a?(String)

    received_digest = Base64.strict_encode64(digest)
    return if body_digest == received_digest

    raise SignatureVerificationError, "Invalid Digest value. Computed SHA-256 digest: #{body_digest}; given: #{received_digest}"
  rescue Starry::ParseError
    raise MalformedHeaderError, 'Content-Digest could not be parsed. It does not contain a valid RFC8941 dictionary.'
  end

  def verified?(account)
    key = Linzer::RSA::Key.new(account.keypair.public_key, digest: 'SHA256')

    Linzer.verify(key, @message, @signature)
  rescue => e
    # Besides Linzer::VerifyError, linzer can raise e.g. NoMethodError while
    # building the signature base from unusual covered components
    Rails.logger.debug { "RFC 9421 verification failed: #{e.class}: #{e.message}" }
    false
  end

  private

  def components
    @components ||= @signature.components
  end

  def signed_headers
    @signed_headers ||= components.reject { |component| component.start_with?('@') }
  end

  def request_body
    @request_body ||= @request.raw_post
  end

  def body_digest
    @body_digest ||= Digest::SHA256.base64digest(request_body)
  end
end
