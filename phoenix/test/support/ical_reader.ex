defmodule Calendex.Mail.IcalReader do
  @moduledoc """
  A strict RFC 5545 reader for the mail tests (mail:V1), ported from the
  Rails build's spec support: Elixir has no standard iCalendar reader
  either. It reads what a calendar client reads: CRLF content lines of at
  most 75 octets, folded lines unfolded, nested BEGIN/END components,
  parameters and escaped TEXT values. Malformed input raises
  ArgumentError, so a test that reads a file proves it parses.
  """

  defmodule Property do
    @moduledoc "One content line: name, parameters (name => value), raw value."
    @enforce_keys [:name, :params, :value]
    defstruct @enforce_keys

    @type t :: %__MODULE__{
            name: String.t(),
            params: %{String.t() => String.t()},
            value: String.t()
          }
  end

  defmodule Component do
    @moduledoc "One component: its name, its properties by name, its children."
    @enforce_keys [:name]
    defstruct name: nil, properties: %{}, components: []

    @type t :: %__MODULE__{
            name: String.t(),
            properties: %{String.t() => [Property.t()]},
            components: [t()]
          }
  end

  @line ~r/\A(?<name>[A-Z0-9-]+)(?<params>(?:;[A-Z0-9-]+=(?:"[^"]*"|[^";:,]*))*):(?<value>.*)\z/iu
  @param ~r/;([A-Z0-9-]+)=("[^"]*"|[^";:,]*)/iu
  @bare_lf ~r/(?<!\r)\n/
  @fold ~r/\r\n[ \t]/

  @doc "The one top-level component in `text`; ArgumentError when it is not RFC 5545."
  @spec parse!(String.t()) :: Component.t()
  def parse!(text) do
    if not String.ends_with?(text, "\r\n") or Regex.match?(@bare_lf, text) do
      raise ArgumentError, "every line must end in CRLF"
    end

    lines = String.split(text, "\r\n")

    if Enum.any?(lines, &(byte_size(&1) > 75)) do
      raise ArgumentError, "a line is over 75 octets"
    end

    @fold
    |> Regex.replace(text, "")
    |> String.split("\r\n")
    |> Enum.drop(-1)
    |> read()
  end

  @doc "The raw value of the first property of that name."
  @spec value(Component.t(), String.t()) :: String.t()
  def value(component, name), do: property(component, name).value

  @doc "The first property of that name; KeyError when there is none."
  @spec property(Component.t(), String.t()) :: Property.t()
  def property(%Component{properties: properties} = component, name) do
    case Map.get(properties, name) do
      [first | _rest] -> first
      nil -> raise KeyError, "no #{name} in #{component.name}"
    end
  end

  @doc "A TEXT value unescaped (RFC 5545 3.3.11)."
  @spec text(Component.t(), String.t()) :: String.t()
  def text(component, name) do
    raw = value(component, name)
    Regex.replace(~r/\\([\\;,nN])/, raw, &unescape/2)
  end

  @doc "The first child component of that name, or nil."
  @spec component(Component.t(), String.t()) :: Component.t() | nil
  def component(%Component{components: components}, name) do
    Enum.find(components, &(&1.name == name))
  end

  defp unescape(_match, char) when char in ["n", "N"], do: "\n"
  defp unescape(_match, char), do: char

  defp read(lines) do
    stack = Enum.reduce(lines, [%Component{name: "ROOT"}], &step/2)

    case stack do
      [%Component{components: [calendar]}] -> calendar
      [_root] -> raise ArgumentError, "not exactly one top-level component"
      _open -> raise ArgumentError, "unclosed component"
    end
  end

  defp step(line, stack) do
    line
    |> content()
    |> apply_line(stack)
  end

  defp apply_line(%Property{name: "BEGIN", value: name}, stack),
    do: [%Component{name: name} | stack]

  defp apply_line(%Property{name: "END", value: name}, [
         %Component{name: name} = closed,
         parent | rest
       ]) do
    [%{parent | components: [finish(closed) | parent.components]} | rest]
  end

  defp apply_line(%Property{name: "END", value: name}, _stack) do
    raise ArgumentError, "END:#{name} closes no open #{name}"
  end

  defp apply_line(%Property{name: name} = property, [open | rest]) do
    properties = Map.update(open.properties, name, [property], &[property | &1])
    [%{open | properties: properties} | rest]
  end

  # Children and repeated properties are gathered newest first.
  defp finish(%Component{} = component) do
    properties = Map.new(component.properties, fn {name, list} -> {name, Enum.reverse(list)} end)
    %{component | properties: properties, components: Enum.reverse(component.components)}
  end

  defp content(line) do
    case Regex.named_captures(@line, line) do
      %{"name" => name, "params" => params, "value" => value} ->
        %Property{name: String.upcase(name), params: params(params), value: value}

      nil ->
        raise ArgumentError, "not a content line: #{inspect(line)}"
    end
  end

  defp params(text) do
    @param
    |> Regex.scan(text, capture: :all_but_first)
    |> Map.new(fn [key, value] -> {String.upcase(key), String.replace(value, "\"", "")} end)
  end
end
