# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Gate
  # Gem licences (rails C5): every bundled gem under an allowed licence, or
  # named as an exception that was read by hand.
  class LicenseAllowList
    # specs: gem specifications; allowed: licence ids; exceptions: gem names.
    def initialize(specs, allowed:, exceptions:)
      @specs = specs
      @allowed = allowed
      @exceptions = exceptions
    end

    # "name version (licences)" for each gem outside the allow-list.
    def offenders
      rejected = @specs.reject { |spec| permitted?(spec) }
      rejected.map { |spec| "#{spec.name} #{spec.version} (#{named(spec)})" }
    end

    private

    def permitted?(spec)
      @exceptions.include?(spec.name) || spec.licenses.intersect?(@allowed)
    end

    def named(spec)
      licenses = spec.licenses
      licenses.empty? ? 'none' : licenses.join(', ')
    end
  end
end
