# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# Reminder follows booking's events once the app is loaded (reminder §I);
# booking never names reminder (rails/packs C1).
::Rails.application.config.after_initialize { ::Reminder.follow }
