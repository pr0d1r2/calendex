# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# The calendar client against the running fake Google, over real HTTP and
# without WebMock (rails T4, spec/integration_helper.rb): each call loads
# what the app itself requires, so an unrequired library fails here
# (calendar B1). The fake answers the bytes of fixtures/google (root C5).
::RSpec.describe(::Calendar) do
  # The tokens Api reads and renews; a stand-in, so no database is needed.
  let(:tokens) do
    ::Struct.new(:access_token, :refresh_token) do
      # Takes a refresh response's access token, as Calendar::Credential#renew.
      def renew(token) = self.access_token = token['access_token']
    end
  end
  let(:connected) { ::Calendar::Oauth.exchange('fake-code')                                                }
  let(:api)       { ::Calendar::Api.new(tokens.new(connected['access_token'], connected['refresh_token'])) }
  let(:week)      { ::Time.utc(2026, 1, 5)...::Time.utc(2026, 1, 12)                                       }
  let(:invite) do
    times = { start_at: ::Time.utc(2026, 1, 5, 10), end_at: ::Time.utc(2026, 1, 5, 10, 30) }
    ::Calendar::Invite.new(id: 42, summary: 'Intro call', **times, email: 'booker@example.com')
  end

  it 'exchanges the code for the fixture tokens' do
    pair = connected.values_at('access_token', 'refresh_token')
    expect(pair).to(eq(%w[ya29.fake-access-token 1//fake-refresh-token]))
  end

  it 'reads the busy week' do
    expect(api.busy(week).first).to(eq(::Time.utc(2026, 1, 5, 10)...::Time.utc(2026, 1, 5, 11)))
  end

  it 'inserts the event with a Meet link' do
    expect(api.insert_event(invite).meet_url).to(match(%r{\Ahttps://meet\.google\.com/[a-z]{3}-[a-z]{4}-[a-z]{3}\z}))
  end

  it 'updates the event' do
    expect(api.update_event('fakeevent0000000000000000', invite).id).to(eq('fakeevent0000000000000000'))
  end

  it 'deletes the event' do
    expect(api.delete_event('fakeevent0000000000000000')).to(be_nil)
  end

  it 'refreshes an expired access token once and retries' do
    expired = ::Calendar::Oauth.exchange('fake-code-expired')
    credential = tokens.new(expired['access_token'], expired['refresh_token'])
    ::Calendar::Api.new(credential).busy(week)
    expect(credential.access_token).to(eq('ya29.fake-access-token'))
  end

  it 'revokes a token' do
    expect(::Calendar::Oauth.revoke(connected['refresh_token'])).to(eq({}))
  end
end
