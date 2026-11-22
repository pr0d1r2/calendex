defmodule Calendex.Booking.Web.BookingControllerTest do
  use CalendexWeb.ConnCase, async: true
  use Oban.Testing, repo: Calendex.Repo

  import Calendex.Booking.Factory, only: [seed: 0, first: 0]

  alias Calendex.Booking.NoticeJob
  alias Calendex.Booking.Record
  alias Calendex.Booking.Token
  alias Calendex.Calendar.Google
  alias Calendex.Repo

  setup do
    %{offering: seed()}
  end

  defp fields(changes \\ %{}) do
    Map.merge(
      %{
        "start_at" => DateTime.to_iso8601(first()),
        "tz" => "Europe/Warsaw",
        "name" => "Ada",
        "email" => "ada@example.com"
      },
      changes
    )
  end

  defp book(conn, changes \\ %{}), do: post(conn, "/intro-30/bookings", fields(changes))

  test "routes POST /:slug/bookings here (root §I)" do
    assert %{plug: Calendex.Booking.Web.BookingController, plug_opts: :create} =
             Phoenix.Router.route_info(CalendexWeb.Router, "POST", "/intro-30/bookings", "x")
  end

  test "books a free slot: 303 /b/:token, only the token's SHA-256 stored (.:V9)", %{conn: conn} do
    conn = book(conn)
    "/b/" <> token = redirected_to(conn, 303)
    assert token =~ ~r/\A[\w-]{43}\z/
    assert Repo.one!(Record).token_sha256 == Token.digest(token)
  end

  test "queues the confirmation after the commit (.:V6)", %{conn: conn} do
    book(conn)
    assert_enqueued(worker: NoticeJob, args: %{"kind" => "confirmation"})
  end

  test "is 422 for an invalid email with the slot page and #errors, booking nothing", %{
    conn: conn
  } do
    html = html_response(book(conn, %{"email" => "not-an-email"}), 422)
    assert html =~ ~s(id="errors")
    assert html =~ ~s(id="booking-form")
    refute Repo.exists?(Record)
  end

  test "is 422 for an unknown tz, showing the owner zone", %{conn: conn} do
    assert html_response(book(conn, %{"tz" => "Mars/Olympus"}), 422) =~ "Times in Europe/Warsaw"
  end

  test "with a required question: 422 without the answer, kept with one", %{conn: conn} do
    Calendex.Availability.Factory.insert(:event_type,
      slug: "asks",
      questions: [%{"key" => "topic", "label" => "Topic", "required" => true}]
    )

    refused = post(conn, "/asks/bookings", fields())
    assert html_response(refused, 422) =~ "Topic needs an answer"

    booked = post(conn, "/asks/bookings", fields(%{"answers" => %{"topic" => "Plans"}}))
    assert redirected_to(booked, 303)
    assert Repo.one!(Record).answers == %{"topic" => "Plans"}
  end

  test "is 409 for a taken slot (booking:V2)", %{conn: conn, offering: offering} do
    Calendex.Booking.Factory.book(offering, first())
    assert html_response(book(conn), 409) =~ "no longer free"
  end

  test "is 404 for an unknown slug", %{conn: conn} do
    assert html_response(post(conn, "/nothing-here/bookings", fields()), 404) =~ ~s(id="problem")
  end

  test "is 503 and books nothing when the fake Google fails (.:V5)", %{conn: conn} do
    Calendex.Calendar.Factory.insert(:calendar_credential)
    bypass = Google.open()
    Bypass.stub(bypass, "POST", "/calendar/v3/freeBusy", &Google.reply(&1, "error-500", 500))
    assert html_response(book(conn), 503) =~ "cannot be reached"
    refute Repo.exists?(Record)
  end

  test "refuses a POST without a CSRF token and books nothing (.:V11)", %{conn: conn} do
    conn =
      conn
      |> init_test_session(%{})
      |> put_private(:plug_skip_csrf_protection, false)

    assert_error_sent 403, fn -> book(conn) end
    refute Repo.exists?(Record)
  end
end
