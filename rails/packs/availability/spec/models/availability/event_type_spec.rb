# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

# availability §I `event_types`, availability:V1.
::RSpec.describe(::Availability::EventType) do
  subject(:event_type) { build(:availability_event_type) }

  let(:defaults) do
    { buffer_before_min: 0, buffer_after_min: 0, min_notice_min: 0, horizon_days: 60, questions: [], active: true }
  end

  it { is_expected.to(validate_presence_of(:slug)) }
  it { is_expected.to(validate_uniqueness_of(:slug)) }
  it { is_expected.to(validate_presence_of(:name)) }
  it { is_expected.to(validate_numericality_of(:duration_min).only_integer.is_in(5..480)) }
  it { is_expected.to(validate_numericality_of(:buffer_before_min).only_integer.is_greater_than_or_equal_to(0)) }
  it { is_expected.to(validate_numericality_of(:buffer_after_min).only_integer.is_greater_than_or_equal_to(0)) }
  it { is_expected.to(validate_numericality_of(:min_notice_min).only_integer.is_greater_than_or_equal_to(0)) }
  it { is_expected.to(validate_numericality_of(:horizon_days).only_integer.is_greater_than_or_equal_to(1)) }
  it { is_expected.to(allow_values('intro-30', 'a', '2026').for(:slug)) }
  it { is_expected.to(validate_exclusion_of(:slug).in_array(described_class::RESERVED_SLUGS)) }

  it 'defaults to no buffers, no notice, 60 days, no questions, active' do
    expect(described_class.new).to(have_attributes(defaults))
  end

  describe 'slug (availability:V1)' do
    it 'refuses anything outside [a-z0-9-]' do
      expect(%w[Intro intro_30 intro/30 intró].map { |slug| build(:availability_event_type, slug:).valid? })
        .to(all(be(false)))
    end

    it 'refuses a trailing newline' do
      expect(build(:availability_event_type, slug: "intro\n")).not_to(be_valid)
    end

    it 'is refused by the database outside [a-z0-9-] too' do
      event_type.slug = 'Intro'
      expect { event_type.save!(validate: false) }
        .to(raise_error(::ActiveRecord::StatementInvalid))
    end
  end

  describe 'duration (availability:V1)' do
    it 'is refused by the database outside 5..480' do
      event_type.duration_min = 481
      expect { event_type.save!(validate: false) }
        .to(raise_error(::ActiveRecord::StatementInvalid))
    end
  end

  describe 'active' do
    it 'must be true or false' do
      expect(build(:availability_event_type, active: nil)).not_to(be_valid)
    end
  end

  describe 'questions' do
    it 'refuses a malformed list' do
      event_type.questions = [{ key: 'x' }]
      event_type.validate
      expect(event_type.errors.of_kind?(:questions, :invalid)).to(be(true))
    end

    it 'reads and writes the admin form text' do
      event_type.questions_text = "Company\nTopic *"
      expect([event_type.questions_text, event_type.questions.pluck('required')])
        .to(eq(["Company\nTopic *", [false, true]]))
    end
  end

  describe '.listed' do
    it 'holds only active ones, by name' do
      later = create(:availability_event_type, name: 'Zoom chat')
      first = create(:availability_event_type, name: 'Intro')
      create(:availability_event_type, active: false)
      expect(described_class.listed).to(eq([first, later]))
    end
  end

  describe '#to_offering' do
    let(:offering) { create(:availability_event_type, slug: 'intro-30', questions_text: 'Topic *').to_offering }
    let(:fields) do
      {
        slug: 'intro-30',
        name: 'Intro call',
        duration_min: 30,
        buffer_before_min: 0,
        buffer_after_min: 0,
        min_notice_min: 0,
        horizon_days: 60
      }
    end

    it 'carries the booker-side fields' do
      expect(offering).to(have_attributes(fields))
    end

    it 'carries the id' do
      expect(offering.id).to(eq(described_class.sole.id))
    end

    it 'carries the questions as values' do
      expect(offering.questions).to(eq([::Availability::Question.new(key: 'topic', label: 'Topic', required: true)]))
    end
  end
end
