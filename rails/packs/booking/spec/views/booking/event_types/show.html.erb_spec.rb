# frozen_string_literal: true

# SPDX-License-Identifier: MIT
require 'rails_helper'
require_relative '../../../support/booking'

# The slot page (root §I `/:slug`): one form posting the root §I fields.
::RSpec.describe('booking/event_types/show') do
  let(:notes) { ::Availability::Question.new(key: 'notes', label: 'Notes', required: false)                             }
  let(:topic) { ::Availability::Question.new(key: 'topic', label: 'Topic', required: true)                              }
  let(:week)  { ::BookingSpec.week([::BookingSpec::FIRST], offering: ::BookingSpec.offering(questions: [topic, notes])) }

  # Renders the page for that form, CSRF on.
  def show(form = ::Booking::Request.new(tz: 'UTC'))
    allow(view).to(receive(:protect_against_forgery?).and_return(true))
    render(template: 'booking/event_types/show', locals: { week:, form: })
  end

  it 'posts the booking form to /:slug/bookings' do
    show
    expect(rendered).to(have_css("form#booking-form[action='/intro-30/bookings'][method='post']"))
  end

  it 'carries a CSRF token in it (.:V11)' do
    show
    expect(rendered).to(have_css("#booking-form input[name='authenticity_token']", visible: :hidden))
  end

  it 'carries tz, name and email (root §I)' do
    show
    expect(rendered).to(have_field('tz', type: :hidden, with: 'UTC').and(have_field('name')).and(have_field('email')))
  end

  it 'asks each question as answers[<q>] (root §I)' do
    show
    expect(rendered).to(have_field('answers[topic]'))
  end

  it 'marks only the required questions' do
    show
    expect(rendered).to(have_css('input[name="answers[notes]"]:not([required])'))
  end

  it 'puts the slot buttons inside the form' do
    show
    expect(rendered).to(have_css("#booking-form button#slot-#{::BookingSpec::FIRST_ID}"))
  end

  it 'shows the reasons of a refused booking, keeping what was typed' do
    show(::Booking::Request.new(tz: 'UTC', name: 'Ada', email: 'nope').tap(&:validate))
    expect(rendered).to(have_css('#errors li', text: 'Email is invalid').and(have_field('name', with: 'Ada')))
  end
end
