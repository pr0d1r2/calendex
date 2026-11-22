defmodule Calendex.Calendar.ErrorTest do
  use ExUnit.Case, async: true

  alias Calendex.Calendar.Error

  test "can be raised by a caller that wants to, message and cause kept" do
    error = %Error{message: "Google unreachable", reason: :timeout}
    assert_raise Error, "Google unreachable", fn -> raise error end
  end
end
