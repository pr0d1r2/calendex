# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

# The request path as logs show it: a path a pack lists in
# config.filter_redirect, which holds a secret token, is [FILTERED] (.:V9).
::RSpec.describe(::CalendexFilteredPath) do
  # The logged path of a request to that path, under those filters.
  def logged(path, filters)
    request = ::ActionDispatch::Request.new(::Rack::MockRequest.env_for(path))
    request.set_header('action_dispatch.redirect_filter', filters)
    request.set_header('action_dispatch.parameter_filter', [:token])
    request.filtered_path
  end

  it 'filters a path a regexp filter matches' do
    expect(logged('/b/secret/reschedule', [%r{\A/b/}])).to(eq('[FILTERED]'))
  end

  it 'filters a path holding a string filter' do
    expect(logged('/login/secret', ['/login/'])).to(eq('[FILTERED]'))
  end

  it 'keeps any other path, its query filtered as Rails does' do
    expect(logged('/admin?token=x', [%r{\A/b/}])).to(eq('/admin?token=[FILTERED]'))
  end

  it 'keeps the path when no filter is set' do
    expect(logged('/b/secret', nil)).to(eq('/b/secret'))
  end
end
