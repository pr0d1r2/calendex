# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# The request path as the logs show it (Rails::Rack::Logger's "Started"
# line): a path that a pack lists in config.filter_redirect holds a secret
# token (/b/:token, /login/:token, root V9), so it shows as [FILTERED], as
# Rails already shows a redirect to it. Prepended to ActionDispatch::Request
# by config/initializers/filter_parameter_logging.rb; the app shell names
# no pack (rails C2), each pack adds its own pattern.
module CalendexFilteredPath
  FILTERED = '[FILTERED]'
  public_constant :FILTERED

  # The path for the log: FILTERED when a redirect filter matches it.
  def filtered_path
    secret? ? ::CalendexFilteredPath::FILTERED : super
  end

  private

  # Whether a redirect filter, String or Regexp, matches the path.
  def secret?
    Array(get_header('action_dispatch.redirect_filter')).any? do |filter|
      filter.is_a?(::String) ? path.include?(filter) : filter.match?(path)
    end
  end
end
