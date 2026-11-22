# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# No real HTTP from a spec: the fake Google is served from fixtures/google
# bytes through WebMock (rails C6, root C5).
::WebMock.disable_net_connect!
