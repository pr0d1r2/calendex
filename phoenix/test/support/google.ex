defmodule Calendex.Calendar.Google do
  @moduledoc """
  The fake Google's forged responses for Bypass (root C5, phoenix C6):
  tests serve the exact bytes of fixtures/google/*.json, the files the
  fake server serves. `open/0` starts a Bypass and points this test
  process's calendar settings at it, with a short timeout.
  """
  import Plug.Conn

  alias Calendex.Calendar.Event
  alias Calendex.Calendar.Invite
  alias Calendex.Calendar.Settings

  @fixtures Path.expand("../../../fixtures/google", __DIR__)

  @doc "The timeout a test that waits one out uses: a moment, not 2 s."
  @spec timeout() :: pos_integer()
  def timeout, do: 500

  @doc "The timeout of every other test: far past any stall, so a reply never times out."
  @spec patient() :: pos_integer()
  def patient, do: 60_000

  @doc "The bytes of fixtures/google/<name>.json."
  @spec fixture(String.t()) :: String.t()
  def fixture(name) do
    @fixtures
    |> Path.join(name <> ".json")
    |> File.read!()
  end

  @doc "fixtures/google/<name>.json, parsed."
  @spec json(String.t()) :: term()
  def json(name) do
    name
    |> fixture()
    |> Jason.decode!()
  end

  @doc "Answers the conn with that fixture's bytes as JSON."
  @spec reply(Plug.Conn.t(), String.t(), pos_integer()) :: Plug.Conn.t()
  def reply(conn, name, status \\ 200) do
    body = fixture(name)

    conn
    |> put_resp_content_type("application/json")
    |> resp(status, body)
  end

  @doc "A Bypass both calendar bases of this process point at, with the `patient/0` timeout."
  @spec open() :: Bypass.t()
  def open do
    bypass = Bypass.open()
    point(bypass, timeout: patient())
    bypass
  end

  @doc "Points this process's calendar bases at the Bypass, with these other settings."
  @spec point(Bypass.t(), keyword()) :: :ok
  def point(bypass, settings) do
    base = "http://localhost:#{bypass.port}"
    Settings.override([api_base: base, oauth_base: base] ++ settings)
  end

  @doc "Shortens this process's timeout to `timeout/0`, for a test that waits one out."
  @spec impatient(Bypass.t()) :: :ok
  def impatient(bypass), do: point(bypass, timeout: timeout())

  @doc """
  A handler that tells `test` `{:held, pid}` and answers that fixture
  only once `pid` gets `:release` (`release/0`): the client's timeout
  runs out first, however slow the machine.
  """
  @spec hold(pid(), String.t()) :: (Plug.Conn.t() -> Plug.Conn.t())
  def hold(test, name) do
    fn conn ->
      send(test, {:held, self()})

      receive do
        :release -> reply(conn, name)
      end
    end
  end

  @doc "Releases the handler `hold/2` holds, once the test saw it held."
  @spec release() :: :ok
  def release do
    receive do
      {:held, pid} -> send(pid, :release)
    after
      patient() -> raise "no request held"
    end

    :ok
  end

  @doc "The request body, read whole."
  @spec body(Plug.Conn.t()) :: {String.t(), Plug.Conn.t()}
  def body(conn) do
    {:ok, body, conn} = read_body(conn)
    {body, conn}
  end

  @doc "The request's JSON body, parsed."
  @spec json_body(Plug.Conn.t()) :: {term(), Plug.Conn.t()}
  def json_body(conn) do
    {body, conn} = body(conn)
    {Jason.decode!(body), conn}
  end

  @doc "The request's form body, decoded."
  @spec form_body(Plug.Conn.t()) :: {map(), Plug.Conn.t()}
  def form_body(conn) do
    {body, conn} = body(conn)
    {URI.decode_query(body), conn}
  end

  @doc "The bearer token the request carried."
  @spec bearer(Plug.Conn.t()) :: String.t() | nil
  def bearer(conn) do
    case get_req_header(conn, "authorization") do
      ["Bearer " <> token] -> token
      _other -> nil
    end
  end

  @doc "The invite of the event fixture: booking 42, Monday 5 January 2026, 10:00-10:30 UTC."
  @spec invite() :: Invite.t()
  def invite do
    %Invite{
      id: 42,
      summary: "Intro call",
      start_at: ~U[2026-01-05 10:00:00Z],
      end_at: ~U[2026-01-05 10:30:00Z],
      email: "booker@example.com"
    }
  end

  @doc "The JSON insert body that invite sends."
  @spec insert_body() :: map()
  def insert_body do
    meet = %{
      "createRequest" => %{
        "requestId" => "42",
        "conferenceSolutionKey" => %{"type" => "hangoutsMeet"}
      }
    }

    Map.put(update_body(), "conferenceData", meet)
  end

  @doc "The JSON update body that invite sends: the insert's without conferenceData."
  @spec update_body() :: map()
  def update_body do
    %{
      "summary" => "Intro call",
      "start" => %{"dateTime" => "2026-01-05T10:00:00Z"},
      "end" => %{"dateTime" => "2026-01-05T10:30:00Z"},
      "attendees" => [%{"email" => "booker@example.com"}]
    }
  end

  @doc "The Event of event.json."
  @spec event() :: Event.t()
  def event,
    do: %Event{id: "fakeevent0000000000000000", meet_url: "https://meet.google.com/aaa-bbbb-ccc"}
end
