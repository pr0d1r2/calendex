# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'flog'

module Gate
  # Method complexity (rails C5): no method's flog score above the threshold.
  class FlogThreshold
    # files: Ruby sources; max: the highest score a method may reach.
    def initialize(files, max:)
      @files = files
      @max = max
      @flog = ::Flog.new(methods: true)
    end

    # "Class#method score" for each method over the threshold.
    def offenders
      totals.filter_map { |name, score| "#{name} #{score.round(1)}" if score > @max }
    end

    private

    def totals
      @flog.flog(*@files)
      @flog.totals
    end
  end
end
