# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Availability
  # What the owner offers to book (availability §I `event_types`,
  # availability:V1): its slug is the booker's path /:slug, so it may not
  # take a path the app already answers.
  class EventType < ::ApplicationRecord
    SLUG = /\A[a-z0-9-]+\z/
    public_constant :SLUG

    # First path segments root §I and the stack serve; a slug there would
    # never be reached.
    RESERVED_SLUGS = %w[admin assets b login logout oauth rails up].freeze
    public_constant :RESERVED_SLUGS

    # Columns a booker-side Availability::Offering carries as they are.
    OFFERED = %w[id slug name duration_min buffer_before_min buffer_after_min min_notice_min horizon_days].freeze
    public_constant :OFFERED

    MINUTES = { only_integer: true, greater_than_or_equal_to: 0 }.freeze
    public_constant :MINUTES

    validates :slug,
              presence: true,
              uniqueness: true,
              format: { with: ::Availability::EventType::SLUG },
              exclusion: { in: ::Availability::EventType::RESERVED_SLUGS }
    validates :name, presence: true
    validates :duration_min, presence: true, numericality: { only_integer: true, in: 5..480 }
    validates :buffer_before_min, :buffer_after_min, :min_notice_min, presence: true, numericality: ::Availability::EventType::MINUTES
    validates :horizon_days, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 1 }
    validates :active, inclusion: { in: [true, false] }
    validate :questions_well_formed

    # Active ones, as / lists them.
    scope :listed, -> { where(active: true).order(:name, :id) }

    # The questions as the admin form's text (Availability::Questions).
    def questions_text = ::Availability::Questions.text(questions)

    # Sets the questions from the admin form's text.
    def questions_text=(text)
      self.questions = ::Availability::Questions.parse(text)
    end

    # The booker-side value other packs read (availability §I).
    def to_offering
      ::Availability::Offering.new(
        **attributes.slice(*::Availability::EventType::OFFERED).symbolize_keys,
        questions: questions.map { |question| ::Availability::Question.new(**question.symbolize_keys) }
      )
    end

    private

    def questions_well_formed
      errors.add(:questions, :invalid) unless ::Availability::Questions.valid?(questions)
    end
  end
end
