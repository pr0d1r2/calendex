# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# Each template compiles once per process (rails V2). Ruby's eval coverage
# keys a template by its path, and a second compile of that path resets the
# hits the first one earned: the report then depends on which compile ran
# last, so on the random order and on the parallel_rspec split. The second
# compile fails the example that caused it instead (rails B4).
module TemplateCompiles
  # Raised by the second compile of one template in this process.
  class Recompiled < ::StandardError; end

  # The app templates compiled so far in this process.
  def self.seen = @seen ||= ::Set.new

  # Records a compile of one of the app's templates, refusing one already
  # compiled. Rails' own (the error pages) are not measured.
  def self.record(identifier)
    return unless identifier.start_with?(::Rails.root.to_s)
    return if seen.add?(identifier)

    raise(::TemplateCompiles::Recompiled, "#{identifier} compiled twice in one process; its coverage would reset")
  end
end

::ActiveSupport::Notifications.subscribe('!compile_template.action_view') do |*, payload|
  ::TemplateCompiles.record(payload[:identifier])
end
