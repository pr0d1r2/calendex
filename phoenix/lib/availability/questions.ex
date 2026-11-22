defmodule Calendex.Availability.Questions do
  @moduledoc """
  Booker questions of an event type (availability §I `questions jsonb`,
  root §I `answers[<q>]`), stored as `[%{"key", "label", "required"}]`
  with the string keys jsonb reads back. The admin form edits them as
  text: one label per line, a trailing `*` marks a required one. The key
  is the label lowercased, transliterated to ASCII, every run of other
  characters turned into `_` and trimmed of `_` (availability README).
  """

  @key ~r/\A[a-z0-9_]+\z/
  @required "*"
  @fields ["key", "label", "required"]

  # Rails' I18n default letter table (availability T3), read when this
  # module compiles: fixtures/questions/transliterate.json, generated from
  # the i18n gem, applied after NFD to every character outside ASCII.
  @letters_file Path.expand("../../../fixtures/questions/transliterate.json", __DIR__)
  @external_resource @letters_file
  @letters_json File.read!(@letters_file)
  @letters Jason.decode!(@letters_json)

  @type question :: %{required(String.t()) => String.t() | boolean()}

  @doc "The stored list for the admin form's text, blank lines skipped."
  @spec parse(String.t() | nil) :: [question()]
  def parse(nil), do: []

  def parse(text) do
    text
    |> String.split("\n")
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.map(&question/1)
  end

  @doc "The admin form's text for a stored list."
  @spec text([question()]) :: String.t()
  def text(questions) do
    Enum.map_join(questions, "\n", &line/1)
  end

  @doc "Whether a stored list is well formed, its keys unique."
  @spec valid?(term()) :: boolean()
  def valid?(questions) when is_list(questions) do
    Enum.all?(questions, &well_formed?/1) and unique_keys?(questions)
  end

  def valid?(_questions), do: false

  @doc ~s(The answer key for a label: `"What to discuss?"` → `"what_to_discuss"`.)
  @spec key(String.t()) :: String.t()
  def key(label) do
    label
    |> String.downcase()
    |> :unicode.characters_to_nfd_binary()
    |> String.replace(~r/\p{Mn}/u, "")
    |> String.replace(~r/[^\x00-\x7f]/u, &Map.get(@letters, &1, &1))
    |> String.replace(~r/[^a-z0-9]+/, "_")
    |> String.trim("_")
  end

  defp question(line) do
    {label, required} = split_required(line)
    %{"key" => key(label), "label" => label, "required" => required}
  end

  # One trailing `*`, as Ruby's delete_suffix: "Topic **" keeps one.
  defp split_required(line) do
    case String.ends_with?(line, @required) do
      true -> {trim_last(line), true}
      false -> {line, false}
    end
  end

  defp trim_last(line) do
    line
    |> String.slice(0..-2//1)
    |> String.trim()
  end

  defp line(%{"label" => label, "required" => true}), do: "#{label} #{@required}"
  defp line(%{"label" => label}), do: label

  defp well_formed?(%{"key" => key, "label" => label, "required" => required} = question)
       when map_size(question) == length(@fields) and is_binary(key) and is_binary(label) and
              is_boolean(required) do
    Regex.match?(@key, key) and String.trim(label) != ""
  end

  defp well_formed?(_question), do: false

  defp unique_keys?(questions) do
    keys = Enum.map(questions, &Map.fetch!(&1, "key"))
    Enum.uniq(keys) == keys
  end
end
