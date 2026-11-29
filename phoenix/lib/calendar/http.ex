defmodule Calendex.Calendar.Http do
  @moduledoc """
  One HTTP exchange with Google, API or OAuth, over OTP's `:httpc` (root
  C5: real HTTP to the fake server). Each request gives up after the
  settings' timeout, 2 s, all of it included (calendar:V3, .:V5): the
  exchange runs in a task and is shut down at that one deadline. httpc's
  own `timeout` starts only once its profile's manager took the request,
  and the caller asks the manager with no timeout at all, so a busy
  manager held a call past any deadline (phoenix/lib/calendar B3). Every
  transport failure becomes a `Calendex.Calendar.Error`.

  Every call goes through the node's own httpc profile, which reuses only
  an idle keep-alive connection and never queues a call behind one in
  flight (calendar:V4). httpc's default profile does queue, up to
  `max_keep_alive_length` 5 deep on at most `max_sessions` 2 connections:
  under load a call waited behind up to 5 others, 50 ms each at the
  fake Google, so a fixed number per second took 250-300 ms
  (phoenix/lib/calendar B1).

  It also keeps every connection it opens (calendar:V5). Once
  `max_sessions` connections are open and all busy, httpc sends further
  calls with `connection: close`; at the default 2 nearly every call under
  load dialled anew, and the fake Google held ~15,700 sockets in TIME_WAIT
  at 800/s (phoenix/lib/calendar B2). The cap is far above any call count
  in flight: 6400/s at 50 ms each is 320.
  """
  alias Calendex.Calendar.Error

  @profile :calendex_calendar
  @profile_options [max_keep_alive_length: 0, max_sessions: 1_000]

  defmodule Request do
    @moduledoc "A request to send: verb, URL, headers, and an optional typed body."
    @enforce_keys [:method, :url]
    defstruct [:method, :url, headers: [], content_type: nil, body: nil]

    @type t :: %__MODULE__{
            method: :post | :patch | :delete,
            url: String.t(),
            headers: [{String.t(), String.t()}],
            content_type: String.t() | nil,
            body: String.t() | nil
          }
  end

  defmodule Reply do
    @moduledoc "A status and its parsed JSON body (`%{}` when the body is empty)."
    alias Calendex.Calendar.Error

    @enforce_keys [:status, :json]
    defstruct @enforce_keys

    @type t :: %__MODULE__{status: pos_integer(), json: term()}

    @doc "The body of a 2xx reply; an error for any other status, its reason `{:status, status}`."
    @spec body(t()) :: {:ok, term()} | {:error, Error.t()}
    def body(%__MODULE__{status: status, json: json}) when status in 200..299, do: {:ok, json}

    def body(%__MODULE__{status: status}),
      do: {:error, %Error{message: "Google answered #{status}", reason: {:status, status}}}
  end

  @doc "Starts the node's httpc profile under `:inets`; once at boot, idempotent."
  @spec start_profile() :: :ok
  def start_profile do
    case :inets.start(:httpc, profile: @profile) do
      {:ok, _pid} -> :ok
      {:error, {:already_started, _pid}} -> :ok
    end

    :ok = :httpc.set_options(@profile_options, @profile)
  end

  @doc "Sends the request, giving up after `timeout` ms in all; its Reply."
  @spec perform(Request.t(), pos_integer()) :: {:ok, Reply.t()} | {:error, Error.t()}
  def perform(%Request{} = request, timeout) do
    task = Task.async(fn -> exchange(request, timeout) end)

    case Task.yield(task, timeout) || Task.shutdown(task, :brutal_kill) do
      {:ok, answer} -> reply(answer)
      _late -> reply({:error, :timeout})
    end
  end

  # httpc's own timeouts stay, so its handler gives the connection up too.
  defp exchange(request, timeout) do
    options = [timeout: timeout, connect_timeout: timeout]

    :httpc.request(
      request.method,
      httpc_request(request),
      options,
      [body_format: :binary],
      @profile
    )
  end

  @doc "A JSON request, verb `:post | :patch | :delete`; a nil body sends none."
  @spec json(:post | :patch | :delete, String.t(), term()) :: Request.t()
  def json(method, url, nil), do: %Request{method: method, url: url}

  def json(method, url, body) do
    %Request{
      method: method,
      url: url,
      content_type: "application/json",
      body: Jason.encode!(body)
    }
  end

  @doc "The request carrying the owner's access token, replacing an earlier one."
  @spec bearer(Request.t(), String.t()) :: Request.t()
  def bearer(%Request{headers: headers} = request, token) do
    kept = List.keydelete(headers, "authorization", 0)
    %{request | headers: [{"authorization", "Bearer " <> token} | kept]}
  end

  @doc "A form POST, as OAuth token and revoke take it."
  @spec form(String.t(), keyword()) :: Request.t()
  def form(url, fields) do
    body = URI.encode_query(fields)

    %Request{
      method: :post,
      url: url,
      content_type: "application/x-www-form-urlencoded",
      body: body
    }
  end

  defp httpc_request(%Request{url: url, headers: headers, body: nil}) do
    {String.to_charlist(url), charlists(headers)}
  end

  defp httpc_request(%Request{url: url, headers: headers, content_type: type, body: body}) do
    {String.to_charlist(url), charlists(headers), String.to_charlist(type), body}
  end

  defp charlists(headers) do
    Enum.map(headers, fn {name, value} ->
      {String.to_charlist(name), String.to_charlist(value)}
    end)
  end

  defp reply({:ok, {{_version, status, _phrase}, _headers, body}}) do
    case parse(body) do
      {:ok, json} -> {:ok, %Reply{status: status, json: json}}
      :error -> {:error, %Error{message: "Google answered no JSON"}}
    end
  end

  defp reply({:error, reason}),
    do: {:error, %Error{message: "Google unreachable", reason: reason}}

  defp parse(""), do: {:ok, %{}}

  defp parse(body) do
    case Jason.decode(body) do
      {:ok, json} -> {:ok, json}
      {:error, _error} -> :error
    end
  end
end
