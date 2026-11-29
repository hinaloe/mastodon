# frozen_string_literal: true

# RFC 9421 (HTTP Message Signatures) support, backported from Mastodon 5.0.
#
# Incoming requests are wrapped through ActionDispatch::Request#rack_request,
# which linzer's Rack adapter handles (it only uses Rack::Request helpers that
# Rack 2.2 also has: #url, #request_method, #authority, #fullpath, #get_header).
#
# Outgoing requests are signed by wrapping a throwaway HTTP::Request with the
# http gem adapter, rather than through linzer's HTTP::Feature as upstream
# does: `client.use(...)` would branch a new HTTP::Client and bypass the
# persistent connection handed over by RequestPool.
require 'linzer'
require 'linzer/rack'
require 'linzer/message/adapter/http_gem/request'

Linzer::Message.register_adapter(HTTP::Request, Linzer::Message::Adapter::HTTPGem::Request)
