# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# Be sure to restart your server when you modify this file.

# Configure parameters to be partially matched (e.g. passw matches password) and filtered from the log file.
# Use this to limit dissemination of sensitive information.
# See the ActiveSupport::ParameterFilter documentation for supported notations and behaviors.
::Rails.application.config.filter_parameters += %i[passw email secret token _key crypt salt certificate otp ssn cvv cvc]

# Paths that hold a secret token are filtered from the log too (root V9):
# each pack lists its own in config.filter_redirect, which filters a
# redirect to them; CalendexFilteredPath filters a request for them.
require ::Rails.root.join('lib/calendex_filtered_path').to_s
::ActiveSupport.on_load(:action_dispatch_request) { prepend(::CalendexFilteredPath) }
