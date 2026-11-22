defmodule Calendex.Mail.Factory do
  @moduledoc "The mail node's public values, as its callers build them (ExMachina)."
  use ExMachina

  alias Calendex.Mail.Booking
  alias Calendex.Mail.Login

  @doc "A booking of the Rails factory's values: 10:00 Warsaw is 09:00 UTC."
  @spec mail_booking_factory() :: Booking.t()
  def mail_booking_factory do
    %Booking{
      id: 42,
      title: "Intro call",
      start_at: ~U[2026-12-07 09:00:00Z],
      end_at: ~U[2026-12-07 09:30:00Z],
      name: "Ada Lovelace",
      email: "ada@example.com",
      time_zone: "Europe/Warsaw",
      url: "http://localhost:3101/b/abc123",
      meet_url: "https://meet.google.com/abc-defg-hij",
      sequence: 0
    }
  end

  @doc "The owner's magic link."
  @spec mail_login_factory() :: Login.t()
  def mail_login_factory do
    %Login{email: "owner@example.com", url: "http://localhost:3101/login/t0k3n"}
  end
end
