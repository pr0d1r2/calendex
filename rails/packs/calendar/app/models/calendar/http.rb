# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# Rails does not load Net::HTTP; in specs WebMock does, which hid this.
require 'net/http'

module Calendar
  # One HTTP request to Google, API or OAuth (root C5: real HTTP to the
  # fake server), sent once (max_retries 0, calendar B3). It gives up 2 s
  # after it starts, connect included (calendar:V3, .:V5): one deadline is
  # set before connect, connect waits at most open_timeout (Net::HTTP wraps
  # the TCP open in Timeout.timeout, its own choice), and every write and
  # read after it waits only what is left (Deadline). Separate 2 s timeouts
  # let a server that trickles its answer hold a call far longer (calendar
  # B2). read_timeout and write_timeout of 2 s back the deadline up where a
  # wait is not re-armed by rbuf_fill or writing. Every transport failure
  # becomes Calendar::Error.
  module Http
    TIMEOUT = 2
    public_constant :TIMEOUT

    VERBS = { post: ::Net::HTTP::Post, patch: ::Net::HTTP::Patch, delete: ::Net::HTTP::Delete }.freeze
    public_constant :VERBS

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

    # The monotonic clock, in seconds.
    def self.clock = ::Process.clock_gettime(::Process::CLOCK_MONOTONIC)

    # Seconds left until a monotonic deadline; 0 once it has passed.
    def self.left(deadline) = [deadline - clock, 0].max

    # Something that expires at a monotonic deadline; answers itself.
    module Expiring
      # Sets the deadline; self.
      def expire_at(deadline) = tap { @deadline = deadline }
    end

    # A Net::BufferedIO whose every wait, read or write, gets only what is
    # left of its deadline. net-protocol reads through rbuf_fill and writes
    # inside writing; each reads its timeout ivar at every wait.
    module Deadline
      include ::Calendar::Http::Expiring

      private

      def rbuf_fill
        @read_timeout = ::Calendar::Http.left(@deadline)
        super
      end

      def writing
        @write_timeout = ::Calendar::Http.left(@deadline)
        super
      end
    end

    # Extends the Net::HTTP of one call: the socket it opens is a Deadline.
    # An extension, not a subclass, so it holds for whatever ::Net::HTTP is
    # when the call is made (WebMock swaps the constant in specs).
    module Connect
      include ::Calendar::Http::Expiring

      private

      # Net::HTTP's hook, called once the socket is open.
      def on_connect
        super
        @socket.extend(::Calendar::Http::Deadline).expire_at(@deadline)
      end
    end

    module_function

    # Sends the request; its Reply.
    def perform(request)
      response = transmit(request)
      ::Calendar::Http::Reply.new(status: Integer(response.code, 10), json: parse(response.body))
    end

    # The raw response; Calendar::Error when Google cannot be reached in time.
    def transmit(request)
      client(request.uri).start { |http| http.request(request) }
    rescue *::Calendar::Http::FAILURES
      raise(::Calendar::Error, 'Google unreachable')
    end

    # The Net::HTTP for one request to uri: connect waits at most TIMEOUT,
    # no wait after it longer, the whole request ends TIMEOUT from now, and
    # nothing is resent.
    def client(uri)
      http = ::Net::HTTP.new(uri.hostname, uri.port)
      http.use_ssl = uri.scheme == 'https'
      http.open_timeout = http.read_timeout = http.write_timeout = ::Calendar::Http::TIMEOUT
      http.max_retries = 0
      http.extend(::Calendar::Http::Connect).expire_at(::Calendar::Http.clock + ::Calendar::Http::TIMEOUT)
    end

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

    # The parsed body; a body that is not a JSON object is a Calendar::Error.
    def parse(body)
      json = body.blank? ? {} : ::JSON.parse(body)
      json.is_a?(::Hash) ? json : raise(::Calendar::Error, 'Google answered no JSON object')
    rescue ::JSON::ParserError
      raise(::Calendar::Error, 'Google answered no JSON')
    end
  end
end
