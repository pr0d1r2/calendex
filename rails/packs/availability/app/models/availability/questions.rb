# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Availability
  # Booker questions of an event type (availability §I `questions jsonb`,
  # root §I `answers[<q>]`), stored as [{key, label, required}] with the
  # string keys jsonb reads back. The admin form edits them as text: one
  # label per line, a trailing `*` marks a required one; the key is the
  # label as `key` reads it (B1).
  module Questions
    KEY = /\A[a-z0-9_]+\z/
    public_constant :KEY

    REQUIRED = '*'
    public_constant :REQUIRED

    FIELDS = %w[key label required].freeze
    public_constant :FIELDS

    module_function

    # The stored list for the admin form's text, blank lines skipped.
    def parse(text) = text.to_s.lines.map(&:strip).compact_blank.map { |line| question(line) }

    # The admin form's text for a stored list.
    def text(questions)
      questions.map { |question| line(question) }
               .join("\n")
    end

    # Whether a stored list is well formed, its keys unique.
    def valid?(questions)
      questions.is_a?(::Array) && questions.all? { |question| well_formed?(question) } &&
        unique_keys?(questions)
    end

    # One stored question from one line of the admin form's text.
    def question(line)
      required = line.end_with?(::Availability::Questions::REQUIRED)
      label = line.delete_suffix(::Availability::Questions::REQUIRED).strip
      { key: key(label), label:, required: }.stringify_keys
    end

    # The answer key for a label (availability README): lowercased,
    # transliterated to ASCII (NFD, marks dropped, then I18n's table for the
    # letters NFD leaves whole; any other letter is `?`), every run of other
    # characters turned into `_` and trimmed of `_`. "" when nothing is left.
    def key(label)
      bare = label.downcase.unicode_normalize(:nfd).gsub(/\p{Mn}/, '')
      ::I18n.transliterate(bare, locale: :en).gsub(/[^a-z0-9]+/, '_').delete_prefix('_').delete_suffix('_')
    end

    # One line of the admin form's text for a stored question.
    def line(question)
      label = question['label']
      question['required'] ? "#{label} #{::Availability::Questions::REQUIRED}" : label
    end

    # Exactly key, label and required, each of its kind.
    def well_formed?(question)
      question.is_a?(::Hash) && question.keys.sort == ::Availability::Questions::FIELDS &&
        ::Availability::Questions::KEY.match?(question['key'].to_s) && text?(question['label']) &&
        [true, false].include?(question['required'])
    end

    # No two questions share a key.
    def unique_keys?(questions)
      keys = questions.pluck('key')
      keys.uniq.size == keys.size
    end

    # A label: text with something in it.
    def text?(label) = label.is_a?(::String) && label.present?
  end
end
