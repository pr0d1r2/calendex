# frozen_string_literal: true

# SPDX-License-Identifier: MIT
module Availability
  # One page per kind of wall-clock range (availability:T2): the list, a
  # form to add one, a button to delete each; owner only (.:V11). A
  # subclass names its model, its form scope and its fields. A refused
  # range renders the page again with 422.
  class RangesController < ::Auth::AdminController
    # GET: the stored ranges and an empty form.
    def index = page(model.new)

    # POST: adds a range, 303 back to the page.
    def create
      range = model.new(params.expect(scope => fields))
      return back(t('availability.ranges.saved')) if range.save

      page(range, status: :unprocessable_content)
    end

    # DELETE /:id: removes a range, 303 back to the page.
    def destroy
      model.find(params.expect(:id)).destroy!
      back(t('availability.ranges.destroyed'))
    end

    private

    def page(range, status: :ok) = render(:index, status:, locals: { ranges: model.listed, range: })

    def back(notice) = redirect_to({ action: :index }, status: :see_other, notice:)
  end
end
