defmodule Calendex.Booking.Request do
  @moduledoc """
  The fields of a booking POST (root §I): `start_at` ISO 8601, `tz`,
  `name`, `email` and `answers[<q>]` for the offering's questions, as
  sent. Invalid means 422; whether the slot is free is asked after
  (booking:V2). The reasons copy Rails' messages (booking README).
  """

  alias Calendex.Availability.Values.Question
  alias Calendex.Booking.Zone

  # Rails' URI::MailTo::EMAIL_REGEXP, the reading's address pattern.
  @email ~r/\A[a-zA-Z0-9.!\#$%&'*+\/=?^_`{|}~-]+@[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?(?:\.[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?)*\z/

  @max 255

  defstruct start_at: "", tz: "", name: "", email: "", answers: %{}

  @type t :: %__MODULE__{
          start_at: String.t(),
          tz: String.t(),
          name: String.t(),
          email: String.t(),
          answers: %{String.t() => String.t()}
        }

  @typedoc "What a valid request books: the UTC start and the columns it fills."
  @type booking :: %{start_at: DateTime.t(), fields: map()}

  @doc "The request of the POST params; anything not a string reads as blank."
  @spec new(map()) :: t()
  def new(params) do
    %__MODULE__{
      start_at: text(params["start_at"]),
      tz: text(params["tz"]),
      name: text(params["name"]),
      email: text(params["email"]),
      answers: answers(params["answers"])
    }
  end

  @doc """
  `{:ok, booking}` when every field holds for these questions, else
  `{:error, reasons}` in Rails' order. Answers are kept only for the
  questions' keys, trimmed, blank ones dropped.
  """
  @spec check(t(), [Question.t()]) :: {:ok, booking()} | {:error, [String.t()]}
  def check(%__MODULE__{} = request, questions) do
    case reasons(request, questions) do
      [] -> {:ok, %{start_at: start_time(request.start_at), fields: fields(request, questions)}}
      reasons -> {:error, reasons}
    end
  end

  @doc "The UTC start of an ISO 8601 time with an offset, or nil."
  @spec start_time(term()) :: DateTime.t() | nil
  def start_time(value) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, moment, _offset} -> whole(moment)
      {:error, _reason} -> nil
    end
  end

  def start_time(_value), do: nil

  @doc "The request's zone when `tz` names one, else nil."
  @spec zone(t()) :: String.t() | nil
  def zone(%__MODULE__{tz: tz}), do: Zone.name(tz)

  defp reasons(request, questions) do
    [
      blank(request.name) && "Name can't be blank",
      long(request.name) && "Name is too long (maximum is #{@max} characters)",
      not Regex.match?(@email, request.email) && "Email is invalid",
      long(request.email) && "Email is too long (maximum is #{@max} characters)",
      is_nil(start_time(request.start_at)) && "Start time is invalid",
      is_nil(zone(request)) && "Zone is invalid"
    ]
    |> Enum.concat(missing(request, questions))
    |> Enum.filter(&is_binary/1)
  end

  defp missing(request, questions) do
    for %Question{required: true} = question <- questions,
        answer(request, question) == "",
        do: "#{question.label} needs an answer"
  end

  defp fields(request, questions) do
    %{
      name: String.trim(request.name),
      email: String.trim(request.email),
      tz: zone(request),
      answers: known_answers(request, questions)
    }
  end

  defp known_answers(request, questions) do
    for question <- questions,
        answer = answer(request, question),
        answer != "",
        into: %{},
        do: {question.key, answer}
  end

  defp answer(request, %Question{key: key}) do
    request.answers
    |> Map.get(key, "")
    |> String.trim()
  end

  defp blank(value), do: String.trim(value) == ""
  defp long(value), do: String.length(value) > @max

  # A start on a whole second compares and stores as the slots' starts do.
  defp whole(%DateTime{microsecond: {0, _precision}} = moment),
    do: DateTime.truncate(moment, :second)

  defp whole(moment), do: moment

  defp text(value) when is_binary(value), do: value
  defp text(_value), do: ""

  defp answers(%{} = answers), do: Map.new(answers, fn {key, value} -> {key, text(value)} end)
  defp answers(_answers), do: %{}
end
