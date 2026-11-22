# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# The fake Google's forged responses for WebMock (root C5): specs serve the
# exact bytes of fixtures/google/*.json, the files the fake server serves.
module CalendarSpec
  # Base of both GOOGLE_* settings in test: the fake server's default.
  BASE = 'http://localhost:3110'
  public_constant :BASE

  module_function

  # The bytes of fixtures/google/<name>.json.
  def fixture(name) = ::Rails.root.join("../fixtures/google/#{name}.json").binread

  # A WebMock response serving that fixture.
  def reply(name, status: 200) = { status:, body: fixture(name), headers: { content_type: 'application/json' } }
end
