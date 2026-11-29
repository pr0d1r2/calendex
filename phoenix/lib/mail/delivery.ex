defmodule Calendex.Mail.Delivery do
  @moduledoc """
  Builds and sends each mail kind (mail §I) through the node's mailer to
  the relay from `SMTP_URL` (.:C7). Delivery is synchronous: callers send
  from their own job: booking's notice (.:V6), the reminder (.:V8) and
  auth's `MagicLinkJob` for the magic link.
  """

  alias Calendex.Mail.Booking
  alias Calendex.Mail.BookingMail
  alias Calendex.Mail.Login
  alias Calendex.Mail.LoginMail
  alias Calendex.Mail.Mailer
  alias Calendex.Mail.Settings

  @booking_kinds [:confirmation, :reschedule, :cancel, :reminder]

  @typedoc "A mail kind that goes to a booking's booker and owner."
  @type booking_kind :: :confirmation | :reschedule | :cancel | :reminder

  @doc "See `Calendex.Mail.deliver/2`."
  @spec deliver(:magic_link | booking_kind(), Login.t() | Booking.t()) :: :ok
  def deliver(:magic_link, %Login{} = login) do
    login
    |> LoginMail.build()
    |> send_mail()
  end

  def deliver(kind, %Booking{} = booking) when kind in @booking_kinds do
    Enum.each([:booker, :owner], &send_mail(BookingMail.build(kind, booking, &1)))
  end

  def deliver(kind, subject) do
    raise ArgumentError, "no mail kind #{inspect(kind)} for #{inspect(subject)}"
  end

  @doc "The booking mail kinds, in the order root §I lists them."
  @spec booking_kinds() :: nonempty_list(booking_kind())
  def booking_kinds, do: @booking_kinds

  defp send_mail(email) do
    Mailer.deliver!(email, Settings.smtp_settings())
    :ok
  end
end
