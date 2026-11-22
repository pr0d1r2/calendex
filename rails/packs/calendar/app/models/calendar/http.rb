# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# Rails does not load Net::HTTP; in specs WebMock does, which hid this.
require 'net/http'

module Calendar
  # One HTTP exchange with Google, API or OAuth (root C5: real HTTP to the
  # fake server). Connect, write and read each give up after 2 s
  # (calendar:V3, .:V5); every transport failure becomes Calendar::Error.
  module Http
    TIMEOUT = 2
    public_constant :TIMEOUT

    VERBS = { post: ::Net::HTTP::Post, patch: ::Net::HTTP::Patch, delete: ::Net::HTTP::Delete }.freeze
    public_constant :VERBS

    OPTIONS = %i[open_timeout write_timeout read_timeout].index_with(::Calendar::Http::TIMEOUT).freeze
    public_constant :OPTIONS

    FAILURES = [::Timeout::Error, ::SystemCallError, ::SocketError, ::IOError, ::OpenSSL::SSL::SSLError].freeze
    public_constant :FAILURES

    # A status and its parsed JSON body ({} when the body is empty).
    Reply =
      ::Data.define(:status, :json) do
        # The body of a 2xx reply; Calendar::Error for any other status.
        def json!
          return json if (200..299).cover?(status)

          raise(::Calendar::Error, "Google answered #{status}")
        end
      end
    public_constant :Reply

    module_function

    # Sends the request; its Reply.
    def perform(request)
      response = transmit(request)
      ::Calendar::Http::Reply.new(status: Integer(response.code, 10), json: parse(response.body))
    end

    # The raw response; Calendar::Error when Google cannot be reached in time.
    def transmit(request)
      uri = request.uri
      ::Net::HTTP.start(uri.hostname, uri.port, **options(uri)) { |http| http.request(request) }
    rescue *::Calendar::Http::FAILURES
      raise(::Calendar::Error, 'Google unreachable')
    end

    # Net::HTTP.start options: the timeouts, and TLS for an https URL.
    def options(uri) = { use_ssl: uri.scheme == 'https', **::Calendar::Http::OPTIONS }

    # A JSON request, verb :post | :patch | :delete; nil body sends none.
    def json(verb, url, body)
      request = ::Calendar::Http::VERBS[verb].new(::URI.parse(url))
      request.content_type = 'application/json'
      request.body = body&.to_json
      request
    end

    # The request carrying the owner's access token.
    def bearer(request, token) = request.tap { request['Authorization'] = "Bearer #{token}" }

    # A form POST, as OAuth token and revoke take it.
    def form(url, fields) = ::Net::HTTP::Post.new(::URI.parse(url)).tap { |request| request.set_form_data(fields) }

    # The parsed body; a body that is not JSON is a Calendar::Error.
    def parse(body)
      body.blank? ? {} : ::JSON.parse(body)
    rescue ::JSON::ParserError
      raise(::Calendar::Error, 'Google answered no JSON')
    end
  end
end
