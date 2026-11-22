# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# Gate checks the tools themselves cannot fail on (rails C5): each returns
# its offenders, and the rake tasks in lib/tasks/gate.rake refuse on any.
module Gate
  # The Ruby sources every gate measures.
  SOURCES = '{app,lib,packs/*/app}/**/*.rb'
  public_constant :SOURCES

  # Prints each offender under its gate; true when there are none.
  def self.clean?(label, offenders, out: $stderr)
    offenders.each { |offender| out.puts("#{label}: #{offender}") }
    offenders.empty?
  end
end
