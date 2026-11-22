# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

::RSpec.describe(::Mailing::LoginMailer) do
  # mail:V2: recipient, subject and body tokens.
  describe '#magic_link' do
    subject(:mail) { described_class.with(login: build(:mailing_login)).magic_link }

    it 'goes to the login address, from the owner' do
      expect(mail).to(have_attributes(to: ['owner@example.com'], from: ['owner@example.com']))
    end

    it 'has a sign-in subject' do
      expect(mail.subject).to(eq('Your calendex sign-in link'))
    end

    it 'carries the link and its limits (.:V9)' do
      expect(mail.body.to_s).to(include('http://localhost:3101/login/t0k3n', 'once, within 15 minutes'))
    end
  end
end
