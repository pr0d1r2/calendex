defmodule Calendex.Mail.DeliveryTest do
  use ExUnit.Case, async: true

  import Calendex.Mail.Factory
  import Swoosh.TestAssertions

  alias Calendex.Mail.Delivery

  # Every message this test process sent, in order.
  defp recipients do
    receive do
      {:email, email} -> [email.to | recipients()]
    after
      0 -> []
    end
  end

  test "sends the magic link to the login address" do
    login = build(:mail_login)
    assert Delivery.deliver(:magic_link, login) == :ok
    assert recipients() == [[{"", "owner@example.com"}]]
  end

  for kind <- Delivery.booking_kinds() do
    test "sends #{kind} to the booker and the owner, one message each" do
      booking = build(:mail_booking)
      assert Delivery.deliver(unquote(kind), booking) == :ok
      assert recipients() == [[{"", "ada@example.com"}], [{"", "owner@example.com"}]]
    end
  end

  test "refuses an unknown kind" do
    booking = build(:mail_booking)
    assert_raise ArgumentError, ~r/invoice/, fn -> Delivery.deliver(:invoice, booking) end
    assert_no_email_sent()
  end

  test "refuses a kind with the wrong subject" do
    booking = build(:mail_booking)
    assert_raise ArgumentError, ~r/magic_link/, fn -> Delivery.deliver(:magic_link, booking) end
  end

  test "booking_kinds/0 lists the booking kinds in root §I order" do
    assert Delivery.booking_kinds() == [:confirmation, :reschedule, :cancel, :reminder]
  end
end
