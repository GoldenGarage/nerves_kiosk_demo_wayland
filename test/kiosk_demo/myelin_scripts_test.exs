defmodule KioskDemo.MyelinScriptsTest do
  use ExUnit.Case, async: true

  alias KioskDemo.MyelinScripts

  @moduletag :tmp_dir

  defp script(dir, source, name, content) do
    folder = Path.join([dir, source, name])
    File.mkdir_p!(folder)
    File.write!(Path.join(folder, "manifest.json"), "{}")
    File.write!(Path.join(folder, "#{name}.js"), content)
    Path.join(dir, source)
  end

  test "adds one line to Myelin's scripts, and keeps everything else", %{tmp_dir: dir} do
    folder = Path.join(dir, "copy")
    assert MyelinScripts.copy!(folder, [Myelin.bundled_dir()], ["http://localhost:4000"]) == :ok
    original = File.read!(Path.join(Myelin.bundled_dir(), "screensaver/screensaver.js"))
    copy = File.read!(Path.join(folder, "screensaver/screensaver.js"))
    assert ["if ([\"http://localhost:4000\"]." <> line, ""] = String.split(copy, original)
    refute line =~ "\n"

    for file <- ["manifest.json", "screensaver.css"] do
      assert File.read!(Path.join([Myelin.bundled_dir(), "screensaver", file])) ==
               File.read!(Path.join([folder, "screensaver", file]))
    end
  end

  test "the last folder with a script counts, and old files go away", %{tmp_dir: dir} do
    first = script(dir, "first", "bar", "first")
    second = script(dir, "second", "bar", "second")
    folder = Path.join(dir, "copy")
    script(dir, "copy", "old", "old")
    MyelinScripts.copy!(folder, [first, second, Path.join(dir, "missing")], [])
    assert File.ls!(folder) == ["bar"]
    assert File.read!(Path.join(folder, "bar/bar.js")) =~ ~r/; second\z/
  end

  test "writes addresses like a browser", %{tmp_dir: dir} do
    source = script(dir, "source", "bar", "")
    folder = Path.join(dir, "copy")
    MyelinScripts.copy!(folder, [source], ["https://Example.com:443/", "http://a.example:80"])

    assert File.read!(Path.join(folder, "bar/bar.js")) =~
             ~s(["https://example.com","http://a.example"])
  end
end
