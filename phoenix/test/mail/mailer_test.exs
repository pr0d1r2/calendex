defmodule Calendex.Mail.MailerTest do
  # Over real SMTP to the running Mailpit (root C7), read back through its
  # HTTP API: the test adapter elsewhere would hide a missing SMTP client or
  # a MIME part mangled on the wire (Rails calendar B1). Each test mails a
  # fresh address, so parallel runs and workers sharing Mailpit stay apart.
  use ExUnit.Case, async: true

  import Calendex.Mail.Factory

  alias Calendex.Mail.BookingMail
  alias Calendex.Mail.IcalReader
  alias Calendex.Mail.Mailer
  alias Calendex.Mail.Settings

  @mailpit System.get_env("MAILPIT", "http://localhost:8025")

  setup_all do
    {:ok, _started} = Application.ensure_all_started(:inets)
    :ok
  end

  defp smtp, do: [adapter: Swoosh.Adapters.SMTP] ++ Settings.smtp_settings()

  defp fresh_address do
    "mail-test-#{System.unique_integer([:positive])}-#{System.os_time()}@example.com"
  end

  defp get_json(path) do
    path
    |> get()
    |> Jason.decode!()
  end

  defp get(path) do
    url = String.to_charlist(@mailpit <> path)
    {:ok, {{_version, 200, _reason}, _headers, body}} = :httpc.request(:get, {url, []}, [], [])
    IO.iodata_to_binary(body)
  end

  defp find(address, tries \\ 50)

  defp find(address, 0), do: flunk("no mail to #{address} in Mailpit")

  defp find(address, tries) do
    query = URI.encode_query(%{"query" => "to:\"#{address}\""})

    case get_json("/api/v1/search?#{query}") do
      %{"messages" => [%{"ID" => id}]} ->
        get_json("/api/v1/message/#{id}")

      %{"messages" => []} ->
        Process.sleep(100)
        find(address, tries - 1)
    end
  end

  test "delivers a booking mail with its invite.ics over SMTP to Mailpit (.:C7, mail:V1)" do
    address = fresh_address()
    email = BookingMail.build(:confirmation, build(:mail_booking, email: address), :booker)

    assert {:ok, _receipt} = Mailer.deliver(email, smtp())

    message = find(address)
    [attachment] = message["Attachments"]

    assert {message["From"]["Address"], message["Subject"]} ==
             {"owner@example.com", email.subject}

    assert {attachment["FileName"], attachment["ContentType"]} == {"invite.ics", "text/calendar"}
    assert message["Text"] =~ "Your booking is confirmed."

    raw = get("/api/v1/message/#{message["ID"]}/raw")
    assert raw =~ ~r{Content-Type: text/calendar;\s+method=REQUEST}

    ics = get("/api/v1/message/#{message["ID"]}/part/#{attachment["PartID"]}")
    calendar = IcalReader.parse!(ics)
    assert IcalReader.value(calendar, "METHOD") == "REQUEST"
  end
end
