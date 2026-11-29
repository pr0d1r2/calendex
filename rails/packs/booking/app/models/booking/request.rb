# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Booking
  # The fields of a booking POST (root §I): `start_at` ISO 8601, `tz`,
  # `name`, `email` and `answers[<q>]` for the offering's questions. Invalid
  # means 422; whether the slot is free is asked after (booking:V2).
  class Request
    include ::ActiveModel::Model
    include ::ActiveModel::Attributes

    attribute :start_at, :string
    attribute :tz, :string
    attribute :name, :string
    attribute :email, :string
    attribute :answers, default: -> { {} }
    attribute :questions, default: -> { [] }

    validates :name, presence: true, length: { maximum: 255 }
    validates :email, format: { with: ::URI::MailTo::EMAIL_REGEXP }, length: { maximum: 255 }
    validates :start_time, presence: { message: :invalid }
    validates :zone, presence: { message: :invalid }
    validate :required_answers

    # The name, trimmed before it is validated.
    def name=(value)
      super(value.to_s.strip)
    end

    # The email, trimmed before it is validated: a pasted address often
    # carries spaces or a newline.
    def email=(value)
      super(value.to_s.strip)
    end

    # The UTC start, or nil when start_at is not ISO 8601.
    def start_time
      ::Time.iso8601(start_at.to_s).utc
    rescue ::ArgumentError
      nil
    end

    # The tz when it names a zone (Area/City or UTC), else nil.
    def zone = ::Booking::Zone.name(tz)

    # The columns it fills: answers only for the offering's question keys.
    def to_attributes = { name:, email:, tz: zone, answers: known_answers }

    private

    def known_answers
      questions.to_h { |question| [question.key, answer(question)] }
               .compact_blank
    end

    def answer(question) = answers.to_h.stringify_keys[question.key].to_s.strip

    def required_answers
      questions.select(&:required).each do |question|
        errors.add(:base, :answer_missing, label: question.label) if answer(question).empty?
      end
    end
  end
end
