defmodule Mix.Tasks.Gate.LicensesTest do
  # Mix.shell is global, so these tests run one at a time.
  use ExUnit.Case, async: false

  alias Mix.Tasks.Gate.Licenses

  @moduletag :tmp_dir

  setup do
    Mix.shell(Mix.Shell.Process)
    on_exit(fn -> Mix.shell(Mix.Shell.IO) end)
  end

  defp package(dir, name, licences) do
    path = Path.join(dir, name)
    File.mkdir_p!(path)
    quoted = Enum.map_join(licences, ",", &"<<\"#{&1}\">>")
    metadata = Path.join(path, "hex_metadata.config")
    File.write!(metadata, "{<<\"licenses\">>,[#{quoted}]}.\n")
  end

  test "passes a package with one allowed licence", %{tmp_dir: dir} do
    package(dir, "dual", ["GPL-3.0", "MIT"])

    assert Licenses.offenders(dir) == []
  end

  test "passes a listed exception", %{tmp_dir: dir} do
    package(dir, "yamerl", ["BSD2-Clause"])

    assert Licenses.offenders(dir) == []
  end

  test "names a package with no allowed licence", %{tmp_dir: dir} do
    package(dir, "copyleft", ["GPL-3.0"])
    package(dir, "silent", [])

    assert Licenses.offenders(dir) == [{"copyleft", ["GPL-3.0"]}, {"silent", []}]
  end

  test "passes this project's dependencies" do
    Licenses.run([])

    assert_received {:mix_shell, :info, ["every dependency licence is allowed"]}
  end

  test "refuses when a package has no allowed licence", %{tmp_dir: dir} do
    package(dir, "copyleft", ["GPL-3.0"])

    assert_raise Mix.Error, "licence not allowed: copyleft (GPL-3.0)", fn ->
      Licenses.run(["--deps-path", dir])
    end
  end
end
