# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Availability
  # /admin/event_types CRUD (root §I, availability:T1, availability:V1),
  # owner only (.:V11). A refused save renders its form again with 422.
  class EventTypesController < ::Auth::AdminController
    FIELDS = %i[
      slug name duration_min buffer_before_min buffer_after_min min_notice_min horizon_days questions_text active
    ].freeze
    public_constant :FIELDS

    # GET /admin/event_types: every event type, active or not.
    def index = render(locals: { event_types: ::Availability::EventType.order(:name, :id) })

    # GET /admin/event_types/new
    def new = render(locals: { event_type: ::Availability::EventType.new })

    # GET /admin/event_types/:id/edit
    def edit = render(locals: { event_type: })

    # POST /admin/event_types
    def create = save(::Availability::EventType.new(event_type_params), :new)

    # PATCH /admin/event_types/:id
    def update = save(event_type.tap { |record| record.assign_attributes(event_type_params) }, :edit)

    # DELETE /admin/event_types/:id
    def destroy
      event_type.destroy!
      back(t('availability.event_types.destroyed'))
    end

    private

    def event_type = ::Availability::EventType.find(params.expect(:id))

    def event_type_params = params.expect(event_type: ::Availability::EventTypesController::FIELDS)

    def save(record, form)
      return back(t('availability.event_types.saved')) if record.save

      render(form, status: :unprocessable_content, locals: { event_type: record })
    end

    def back(notice) = redirect_to(admin_event_types_path, status: :see_other, notice:)
  end
end
