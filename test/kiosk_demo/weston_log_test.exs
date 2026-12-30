defmodule KioskDemo.WestonLogTest do
  # Not async because it changes the log level
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias KioskDemo.WestonLog

  doctest WestonLog

  setup do
    level = Logger.level()
    Logger.configure(level: :info)
    on_exit(fn -> Logger.configure(level: level) end)
  end

  test "drops all kinds of duplicate scroll events" do
    for event <- 404..406 do
      line = "[16:49:14.531] unknown libinput event #{event}"
      assert capture_log(fn -> WestonLog.log(line) end) == ""
    end
  end

  test "keeps other unknown events" do
    for event <- [40, 403, 407, 4040, 1404] do
      line = "[16:49:14.531] unknown libinput event #{event}"
      assert capture_log(fn -> WestonLog.log(line) end) =~ "weston: " <> line
    end
  end

  test "logs everything else with a prefix" do
    line = "[16:48:32.278] Using GL renderer"
    assert capture_log(fn -> WestonLog.log(line) end) =~ "[info] weston: " <> line
  end

  test "logs output that isn't valid UTF-8" do
    assert capture_log(fn -> WestonLog.log("EDID make '" <> <<0xFF>> <> "'") end) =~
             "weston: EDID make '\uFFFD'"
  end
end
