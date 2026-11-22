# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'flay'

module Gate
  # Structural duplication (rails C5): no code of the given mass or more
  # appears twice.
  class FlayDuplication
    # files: Ruby sources; mass: the smallest duplicate that counts.
    def initialize(files, mass:)
      @files = files
      @mass = mass
    end

    # "file:line, file:line" for each group of duplicates.
    def offenders
      flay = ::Flay.new(mass: @mass)
      flay.process(*@files)
      flay.analyze.map { |item| spots(item) }
    end

    private

    def spots(item)
      lines = item.locations.map { |spot| "#{spot.file}:#{spot.line}" }
      lines.join(', ')
    end
  end
end
