# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'
require_relative '../../support/google'

# One HTTP exchange with Google (root C5, calendar:V3, .:V5).
::RSpec.describe(::Calendar::Http) do
  let(:url)     { "#{::CalendarSpec::BASE}/token"                                            }
  let(:request) { described_class.form(url, grant_type: 'refresh_token', refresh_token: 'r') }

  describe '.perform' do
    it 'answers the status and the parsed fixture body' do
      stub_request(:post, url).to_return(::CalendarSpec.reply('token'))
      expect(described_class.perform(request))
        .to(eq(described_class::Reply.new(status: 200, json: ::JSON.parse(::CalendarSpec.fixture('token')))))
    end

    it 'opens plain HTTP for an http base' do
      expect(described_class.client(request.uri).use_ssl?).to(be(false))
    end

    it 'caps connect, and backstops every read and write, at 2 s (calendar:V3, .:V5)' do
      client = described_class.client(request.uri)
      expect([client.open_timeout, client.read_timeout, client.write_timeout]).to(eq([2, 2, 2]))
    end

    it 'never resends a request by itself (calendar B3)' do
      expect(described_class.client(request.uri).max_retries).to(eq(0))
    end

    it 'uses TLS for an https base' do
      expect(described_class.client(::URI.parse('https://oauth2.example.test/token')).use_ssl?).to(be(true))
    end

    it 'turns a JSON body that is no object into Calendar::Error (.:V6)' do
      stub_request(:post, url).to_return(status: 200, body: '[]')
      expect { described_class.perform(request) }
        .to(raise_error(::Calendar::Error, 'Google answered no JSON object'))
    end

    it 'reads an empty body as {}' do
      stub_request(:post, url).to_return(status: 204, body: '')
      expect(described_class.perform(request).json).to(eq({}))
    end

    it 'turns a timeout into Calendar::Error (.:V5)' do
      stub_request(:post, url).to_timeout
      expect { described_class.perform(request) }
        .to(raise_error(::Calendar::Error, 'Google unreachable'))
    end

    it 'turns a refused connection into Calendar::Error, keeping the cause' do
      stub_request(:post, url).to_raise(::Errno::ECONNREFUSED)
      expect { described_class.perform(request) }
        .to(raise_error(an_instance_of(::Calendar::Error).and(having_attributes(cause: be_a(::Errno::ECONNREFUSED)))))
    end

    it 'turns a body that is not JSON into Calendar::Error' do
      stub_request(:post, url).to_return(status: 502, body: '<html>')
      expect { described_class.perform(request) }
        .to(raise_error(::Calendar::Error, 'Google answered no JSON'))
    end
  end

  # A server on a real socket that answers 200 one header line every
  # 0.4 s for ~3.2 s: no single wait reaches 2 s, the whole call does.
  describe 'against a server that trickles its answer' do
    let(:server) { ::TCPServer.new('localhost', 0) }
    let(:url)    { "http://localhost:#{server.addr[1]}/token" }

    # Reads the request, then sends the status and slow header lines.
    def trickle(client)
      client.readpartial(4096)
      client.write("HTTP/1.1 200 OK\r\n")
      8.times { slow_line(client) }
      client.write("Content-Length: 2\r\n\r\n{}")
    end

    # One header line after 0.4 s.
    def slow_line(client)
      sleep(0.4)
      client.write("X-Slow: 1\r\n")
    end

    # Answers one connection slowly, then closes it; a client gone is fine.
    def serve(client)
      trickle(client)
    rescue ::IOError, ::SystemCallError
      nil
    ensure
      client.close
    end

    # The message of the error a call raises, or nil.
    def failure
      described_class.perform(request) && nil
    rescue ::Calendar::Error => e
      e.message
    end

    # The failure of a call and the seconds it took.
    def timed_call
      started = described_class.clock
      [failure, described_class.clock - started]
    end

    around do |example|
      ::WebMock.allow_net_connect!
      thread = ::Thread.new { serve(server.accept) }
      example.run
    ensure
      ::WebMock.disable_net_connect!
      thread.join
      server.close
    end

    it 'gives up the whole call after 2 s (calendar:V3, .:V5, B2)' do
      expect(timed_call).to(match(['Google unreachable', be_between(1.9, 2.5)]))
    end
  end

  # The deadline overrides private net-protocol and net-http methods; an
  # upgrade that renames one would silently drop the 2 s cap.
  describe 'the overridden library hooks' do
    it 'still exist in net-protocol (Net::BufferedIO#rbuf_fill, #writing)' do
      expect(%i[rbuf_fill writing].map { ::Net::BufferedIO.private_method_defined?(it) }).to(eq([true, true]))
    end

    it 'still exist in net-http (Net::HTTP#on_connect)' do
      expect(::Net::HTTP.private_method_defined?(:on_connect)).to(be(true))
    end
  end

  # A server that reads a DELETE and never answers: Net::HTTP's own retry
  # of an idempotent request would open a second connection (calendar B3).
  describe 'against a server that never answers' do
    let(:server)  { ::TCPServer.new('localhost', 0)                                                        }
    let(:request) { described_class.json(:delete, "http://localhost:#{server.addr[1]}/calendar/v3/e", nil) }
    let(:seen)    { ::Queue.new                                                                            }

    # Counts each connection, reads its request and holds it open, until
    # the server closes.
    def hold(server)
      loop { seen << server.accept.tap { it.readpartial(4096) } }
    rescue ::IOError, ::SystemCallError
      nil
    end

    around do |example|
      ::WebMock.allow_net_connect!
      thread = ::Thread.new { hold(server) }
      example.run
    ensure
      ::WebMock.disable_net_connect!
      server.close
      thread.join
      seen.size.times { seen.pop.close }
    end

    # The message of the error the call raises, then the connections seen.
    def outcome
      described_class.perform(request)
    rescue ::Calendar::Error => e
      [e.message, seen.size]
    end

    it 'sends the request once, then fails at the deadline' do
      expect(outcome).to(eq(['Google unreachable', 1]))
    end
  end

  describe '.left' do
    it 'is never below 0 once the deadline has passed' do
      expect(described_class.left(described_class.clock - 1)).to(eq(0))
    end
  end

  describe '.json' do
    it 'carries a JSON body' do
      json = described_class.json(:post, url, { a: 1 })
      expect([json.content_type, json.body]).to(eq(['application/json', '{"a":1}']))
    end

    it 'sends no body when there is none' do
      expect(described_class.json(:delete, url, nil).body).to(be_nil)
    end
  end

  describe '.bearer' do
    it 'sets the access token, replacing an earlier one' do
      request = described_class.bearer(described_class.json(:delete, url, nil), 'old')
      expect(described_class.bearer(request, 'new')['Authorization']).to(eq('Bearer new'))
    end
  end

  describe '.form' do
    it 'posts form fields' do
      expect(request.body).to(eq('grant_type=refresh_token&refresh_token=r'))
    end
  end

  describe ::Calendar::Http::Reply do
    it 'hands out the body of a 2xx' do
      expect(described_class.new(status: 204, json: {}).json!).to(eq({}))
    end

    it 'raises Calendar::Error for any other status' do
      expect { described_class.new(status: 500, json: {}).json! }
        .to(raise_error(::Calendar::Error, 'Google answered 500'))
    end
  end
end
