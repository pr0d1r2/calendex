# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Mailing
  # A magic link as mail sees it (mail §I): auth builds the absolute
  # `/login/:token` url and decides the email is the owner's (.:V9).
  Login = ::Data.define(:email, :url)
  public_constant :Login
end
