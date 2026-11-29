# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

# The booking POST fields (root §I): invalid is 422.
::RSpec.describe(::Booking::Request) do
  let(:question) { ::Availability::Question.new(key: 'topic', label: 'Topic', required: true)  }
  let(:optional) { ::Availability::Question.new(key: 'notes', label: 'Notes', required: false) }
  let(:fields) do
    {
      start_at: '2026-12-07T08:00:00Z',
      tz: 'Europe/Warsaw',
      name: 'Ada',
      email: 'ada@example.com',
      answers: { topic: ' Plans ', other: 'x' },
      questions: [question, optional]
    }
  end

  # The request with those fields changed.
  def form(**changes) = described_class.new(**fields, **changes)

  # The errors on one attribute after validation.
  def errors_on(attribute, **changes) = form(**changes).tap(&:validate).errors[attribute]

  it 'is valid with every field' do
    expect(form).to(be_valid)
  end

  it 'reads start_at as UTC' do
    expect(form(start_at: '2026-12-07T09:00:00+01:00').start_time).to(eq(::Time.utc(2026, 12, 7, 8)))
  end

  it 'refuses a start that is not ISO 8601' do
    expect(errors_on(:start_time, start_at: 'tomorrow')).to(include('is invalid'))
  end

  it 'refuses an unknown zone' do
    expect(errors_on(:zone, tz: 'Mars/Olympus')).to(include('is invalid'))
  end

  it 'refuses an invalid email' do
    expect(form(email: 'not-an-email')).not_to(be_valid)
  end

  it 'refuses a blank name' do
    expect(form(name: ' ')).not_to(be_valid)
  end

  it 'refuses a missing required answer, by its label' do
    expect(form(answers: {}).tap(&:validate).errors.full_messages).to(eq(['Topic needs an answer']))
  end

  it 'keeps only the answers to its questions, trimmed, blank ones left out' do
    expect(form.to_attributes[:answers].symbolize_keys).to(eq(topic: 'Plans'))
  end

  it 'trims the email before validating it, as a pasted address carries spaces' do
    expect(form(email: " ada@example.com\n")).to(be_valid)
  end

  it 'fills the booker columns, trimmed' do
    expect(form(name: ' Ada ', email: ' ada@example.com ').to_attributes.values_at(:name, :email, :tz))
      .to(eq(%w[Ada ada@example.com Europe/Warsaw]))
  end

  it 'has no questions or answers by default' do
    blank = described_class.new(tz: 'UTC')
    expect([blank.answers, blank.questions]).to(eq([{}, []]))
  end
end
