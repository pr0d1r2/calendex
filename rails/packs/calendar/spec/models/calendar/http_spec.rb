# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'
require_relative '../../support/google'

# One HTTP exchange with Google (root C5, calendar:V3, .:V5).
::RSpec.describe(::Calendar::Http) do
  let(:url)     { "#{::CalendarSpec::BASE}/token"                                            }
  let(:request) { described_class.form(url, grant_type: 'refresh_token', refresh_token: 'r') }

  # Performs a request and answers the options Net::HTTP.start received.
  def start_options(request)
    allow(::Net::HTTP).to(receive(:start).and_call_original)
    described_class.perform(request)
    options = nil
    expect(::Net::HTTP).to(have_received(:start)) { |*, **kwargs| options = kwargs }
    options
  end

  describe '.perform' do
    it 'answers the status and the parsed fixture body' do
      stub_request(:post, url).to_return(::CalendarSpec.reply('token'))
      expect(described_class.perform(request))
        .to(eq(described_class::Reply.new(status: 200, json: ::JSON.parse(::CalendarSpec.fixture('token')))))
    end

    it 'gives up connect, write and read after 2 s (calendar:V3, .:V5)' do
      stub_request(:post, url).to_return(::CalendarSpec.reply('token'))
      expect(start_options(request)).to(eq(use_ssl: false, open_timeout: 2, write_timeout: 2, read_timeout: 2))
    end

    it 'uses TLS for an https base' do
      stub_request(:post, 'https://oauth2.example.test/token').to_return(::CalendarSpec.reply('token'))
      expect(start_options(described_class.form('https://oauth2.example.test/token', {}))).to(include(use_ssl: true))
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

  describe '.json' do
    it 'carries a JSON body' do
      json = described_class.json(::Net::HTTP::Post, url, { a: 1 })
      expect([json.content_type, json.body]).to(eq(['application/json', '{"a":1}']))
    end

    it 'sends no body when there is none' do
      expect(described_class.json(::Net::HTTP::Delete, url, nil).body).to(be_nil)
    end
  end

  describe '.bearer' do
    it 'sets the access token, replacing an earlier one' do
      request = described_class.bearer(described_class.json(::Net::HTTP::Delete, url, nil), 'old')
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
