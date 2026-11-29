defmodule Calendex.Booking.Web.SlotLive do
  @moduledoc """
  The slot page (root §I `/:slug?week&tz`, phoenix C3): a LiveView over
  the socket at `/live`, rendered by `EventTypeController` (and, 422, by
  `BookingController`) with a session of `slug`, `week`, `tz`, the week
  the controller computed (`slots`, `Week.pack/2`) and, after a refused
  POST, the fields sent and their `errors`. Both mounts of one page view,
  the HTTP render and the socket's, show that one week: one free/busy
  per view. A mount without it, or with one over 10 s old (a reconnect),
  computes the week itself (.:V5). It is one form
  `#booking-form` posting to `/:slug/bookings` (booking README): a slot
  button submits it to the LiveView, which keeps the fields, adds the
  start as a hidden `start_at` and sets `phx-trigger-action`, so the
  booking itself is the plain HTTP POST every build serves (.:V1, `bench`
  posts it as is). Without JavaScript the button posts the form directly.
  """
  use CalendexWeb, :live_view

  alias Calendex.Availability
  alias Calendex.Booking.Request
  alias Calendex.Booking.Web.Days
  alias Calendex.Booking.Web.Pages
  alias Calendex.Booking.Week

  @doc "Builds the week of the session's slug, week and zone; a gone slug reloads the page."
  @impl Phoenix.LiveView
  @spec mount(term(), map(), Phoenix.LiveView.Socket.t()) :: {:ok, Phoenix.LiveView.Socket.t()}
  def mount(_params, %{"slug" => slug} = session, socket) do
    case Availability.event_type(slug) do
      nil -> {:ok, redirect(socket, to: "/" <> slug)}
      offering -> {:ok, assign_page(socket, offering, session)}
    end
  end

  @doc "A slot button: keep the fields, add the start, post the form over HTTP."
  @impl Phoenix.LiveView
  @spec handle_event(String.t(), map(), Phoenix.LiveView.Socket.t()) ::
          {:noreply, Phoenix.LiveView.Socket.t()}
  def handle_event("book", params, socket) do
    request = Request.new(params)
    {:noreply, assign(socket, form: request, start_at: request.start_at, trigger: true)}
  end

  @doc "The heading, the reasons of a refused POST, the fields and the week's slots."
  @impl Phoenix.LiveView
  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    ~H"""
    <main>
      <h1>{@offering.name}</h1>
      <p>{@offering.duration_min} min</p>
      <div :if={@errors != []} id="errors">
        <p>The booking was not made:</p>
        <ul>
          <li :for={reason <- @errors}>{reason}</li>
        </ul>
      </div>
      <.form
        for={%{}}
        action={"/#{@offering.slug}/bookings"}
        id="booking-form"
        phx-submit="book"
        phx-trigger-action={@trigger}
      >
        <input type="hidden" name="tz" value={@week.tz} autocomplete="off" />
        <input :if={@start_at} type="hidden" name="start_at" value={@start_at} />
        <p>
          <label for="name">Your name</label>
          <input type="text" name="name" id="name" value={@form.name} required autocomplete="name" />
        </p>
        <p>
          <label for="email">Your email</label>
          <input
            type="email"
            name="email"
            id="email"
            value={@form.email}
            required
            autocomplete="email"
          />
        </p>
        <p :for={question <- @offering.questions}>
          <label for={"answers_#{question.key}"}>{question.label}</label>
          <span :if={question.required}>(required)</span>
          <input
            type="text"
            name={"answers[#{question.key}]"}
            id={"answers_#{question.key}"}
            value={Map.get(@form.answers, question.key)}
            required={question.required}
            autocomplete="off"
          />
        </p>
        <p>Pick a time to book it</p>
        <Days.days week={@week} path={"/#{@offering.slug}"} />
      </.form>
    </main>
    """
  end

  defp assign_page(socket, offering, session) do
    zone = Pages.zone(session["tz"])
    fields = Map.get(session, "form", %{})

    assign(socket,
      page_title: "#{offering.name} - Calendex",
      offering: offering,
      week: Week.reused(session["slots"], offering, zone, session["week"]),
      form: Request.new(fields),
      errors: Map.get(session, "errors", []),
      start_at: nil,
      trigger: false
    )
  end
end
