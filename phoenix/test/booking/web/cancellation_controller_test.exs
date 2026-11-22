defmodule Calendex.Booking.Web.CancellationControllerTest do
  use CalendexWeb.ConnCase, async: true
  use Oban.Testing, repo: Calendex.Repo

  import Calendex.Booking.Factory

  alias Calendex.Booking.NoticeJob
  alias Calendex.Booking.Record
  alias Calendex.Repo

  setup do
    %{booking: book(seed(), first(), token: "t0k")}
  end

  test "cancels: 303 /b/:token, the notice queued (.:V7)", %{conn: conn, booking: booking} do
    assert redirected_to(post(conn, "/b/t0k/cancel"), 303) == "/b/t0k"
    assert cancelled?(booking)
    assert_enqueued(worker: NoticeJob, args: %{"id" => booking.id, "kind" => "cancel"})
  end

  test "a second cancel answers 303 and queues nothing more", %{conn: conn} do
    post(conn, "/b/t0k/cancel")
    assert redirected_to(post(conn, "/b/t0k/cancel"), 303) == "/b/t0k"
    assert length(all_enqueued(worker: NoticeJob)) == 1
  end

  test "is 410 once the booking started (booking:V4)", %{conn: conn} do
    book(seed_offering(), DateTime.add(first(), -60, :day), token: "old")
    assert html_response(post(conn, "/b/old/cancel"), 410) =~ ~s(id="problem")
  end

  test "refuses a POST without a CSRF token, changing nothing (.:V11)", %{
    conn: conn,
    booking: booking
  } do
    conn =
      conn
      |> init_test_session(%{})
      |> put_private(:plug_skip_csrf_protection, false)

    assert_error_sent 403, fn -> post(conn, "/b/t0k/cancel") end
    refute cancelled?(booking)
  end

  defp cancelled?(booking) do
    Record
    |> Repo.get!(booking.id)
    |> Record.cancelled?()
  end

  defp seed_offering, do: Calendex.Availability.Factory.offering()
end
