defmodule Calendex.Mail do
  @moduledoc """
  The mail node: SMTP delivery, mail templates, the .ics builder (mail §I).
  Its boundary deps are the hub graph's (phoenix/lib C1) plus the core and
  web shells, which name no node (phoenix C2). Callers build a
  `Calendex.Mail.Booking` or `Calendex.Mail.Login` from their own records.
  """
  use Boundary, top_level?: true, deps: [Calendex, CalendexWeb], exports: [Booking, Login]

  alias Calendex.Mail.Booking
  alias Calendex.Mail.Delivery
  alias Calendex.Mail.Ics
  alias Calendex.Mail.Login
  alias Calendex.Mail.Settings

  @typedoc "A mail kind that goes to a booking's booker and owner."
  @type booking_kind :: Delivery.booking_kind()

  @doc """
  Sends one kind of mail over SMTP, synchronously (mail §I): `:magic_link`
  with a `Login`, or a `booking_kinds/0` kind with a `Booking`, which goes
  to the booker and, as a separate message, to the owner. Raises
  ArgumentError for any other pair, Swoosh.DeliveryError when the SMTP
  server refuses the mail.
  """
  @spec deliver(:magic_link | booking_kind(), Login.t() | Booking.t()) :: :ok
  defdelegate deliver(kind, subject), to: Delivery

  @doc "The booking mail kinds, in the order root §I lists them."
  @spec booking_kinds() :: nonempty_list(booking_kind())
  defdelegate booking_kinds, to: Delivery

  @doc """
  The owner's address (root §I `CALENDEX_OWNER_EMAIL`, read at boot):
  ORGANIZER of every .ics (.:V7), sender of every mail, recipient of the
  owner's copies.
  """
  @spec owner_email() :: String.t()
  defdelegate owner_email, to: Settings

  @doc "RFC 5545 text for a booking; method `REQUEST` or `CANCEL` (mail §I, .:V7)."
  @spec ics(Booking.t(), String.t(), non_neg_integer()) :: String.t()
  def ics(booking, method, sequence), do: Ics.build(booking, method, sequence)
end
