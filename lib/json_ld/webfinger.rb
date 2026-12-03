# frozen_string_literal: true
# Preloaded from https://purl.archive.org/socialweb/webfinger (FEP-2c59),
# which Mastodon 4.6 and later reference in the @context of actors, so that
# compacting their LD-signed activities does not fetch it each time
require 'json/ld'
class JSON::LD::Context
  add_preloaded("http://purl.archive.org/socialweb/webfinger") do
    new(term_definitions: {
      "webfinger" => TermDefinition.new("webfinger", id: "https://purl.archive.org/socialweb/webfinger#webfinger", type_mapping: "http://www.w3.org/2001/XMLSchema#string"),
      "wf" => TermDefinition.new("wf", id: "https://purl.archive.org/socialweb/webfinger#", simple: true, prefix: true),
      "xsd" => TermDefinition.new("xsd", id: "http://www.w3.org/2001/XMLSchema#", simple: true, prefix: true)
    })
  end
  alias_preloaded("https://purl.archive.org/socialweb/webfinger", "http://purl.archive.org/socialweb/webfinger")
end
