# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'

# Booker questions as stored and as the admin form edits them.
::RSpec.describe(::Availability::Questions) do
  let(:company) { { key: 'company', label: 'Company', required: false }.stringify_keys                 }
  let(:topic)   { { key: 'what_to_discuss', label: 'What to discuss?', required: true }.stringify_keys }

  # The company question with one field changed.
  def company_with(**field) = company.merge(field.stringify_keys)

  describe '.parse' do
    it 'reads one question per line, a trailing * marking it required' do
      expect(described_class.parse("Company\nWhat to discuss? *\n")).to(eq([company, topic]))
    end

    it 'skips blank lines and surrounding spaces' do
      expect(described_class.parse("\n  Company  \r\n\n")).to(eq([company]))
    end

    it 'reads nothing from nil' do
      expect(described_class.parse(nil)).to(eq([]))
    end
  end

  describe '.text' do
    it 'writes what parse reads' do
      expect(described_class.text([company, topic])).to(eq("Company\nWhat to discuss? *"))
    end
  end

  describe '.valid?' do
    it 'accepts well-formed questions' do
      expect(described_class.valid?([company, topic])).to(be(true))
    end

    it 'accepts none' do
      expect(described_class.valid?([])).to(be(true))
    end

    it 'refuses what is not a list' do
      expect(described_class.valid?(company)).to(be(false))
    end

    it 'refuses an item that is not a question' do
      expect(described_class.valid?(['Company'])).to(be(false))
    end

    it 'refuses a key outside [a-z0-9_]' do
      expect(described_class.valid?([company_with(key: 'Com pany')])).to(be(false))
    end

    it 'refuses a label that parameterizes to no key' do
      expect(described_class.valid?(described_class.parse('?? *'))).to(be(false))
    end

    it 'refuses a blank label' do
      expect(described_class.valid?([company_with(label: ' ')])).to(be(false))
    end

    it 'refuses a label that is not text' do
      expect(described_class.valid?([company_with(label: 1)])).to(be(false))
    end

    it 'refuses a required flag that is not a boolean' do
      expect(described_class.valid?([company_with(required: 'yes')])).to(be(false))
    end

    it 'refuses another field' do
      expect(described_class.valid?([company_with(type: 'text')])).to(be(false))
    end

    it 'refuses two questions with one key' do
      expect(described_class.valid?(described_class.parse("Company\ncompany *"))).to(be(false))
    end
  end
end
