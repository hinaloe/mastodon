# frozen_string_literal: true

require 'rails_helper'

# WebAuthn decodes CBOR sent by the client before verifying it. The decoder
# must not build objects such as Regexp from CBOR tags (GHSA-g35w-vq7x-8qcv).
describe 'CBOR decoding of WebAuthn responses' do
  it 'does not compile a regular expression from CBOR tag 35' do
    # tag 35 (regular expression) wrapping the text string "(a+)+$"
    payload = "\xD8\x23\x66(a+)+$".b

    allow(Regexp).to receive(:new).and_call_original

    decoded = CBOR.decode(payload)

    expect(decoded).to_not be_a(Regexp)
    expect(Regexp).to_not have_received(:new).with('(a+)+$')
  end
end
