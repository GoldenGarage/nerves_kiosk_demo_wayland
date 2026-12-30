defmodule KioskDemo.DisplayTest do
  # Not async because it checks everything that's logged
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias KioskDemo.Display

  doctest Display

  @moduletag :tmp_dir

  defp connector(dir, name, status) do
    path = Path.join(dir, name)
    File.mkdir_p!(path)
    File.write!(Path.join(path, "status"), status <> "\n")
  end

  test "list/1 finds displays, but not the writeback connector", %{tmp_dir: dir} do
    assert Display.list(Path.join(dir, "missing")) == %{}

    connector(dir, "card1-HDMI-A-1", "disconnected")
    connector(dir, "card1-Writeback-1", "connected")
    assert Display.list(dir) == %{}

    connector(dir, "card1-HDMI-A-2", "connected")
    assert Display.list(dir) == %{"HDMI-A-2" => ""}

    File.write!(Path.join(dir, "card1-HDMI-A-2/edid"), <<0, 255>>)
    assert Display.list(dir) == %{"HDMI-A-2" => <<0, 255>>}
  end

  test "modes/2 returns the connector's modes in order", %{tmp_dir: dir} do
    connector(dir, "card0-HDMI-A-1", "connected")
    assert Display.modes(dir, "HDMI-A-1") == []

    File.write!(Path.join(dir, "card0-HDMI-A-1/modes"), "3840x2160\n1920x1080\n")
    assert Display.modes(dir, "HDMI-A-1") == ["3840x2160", "1920x1080"]
    assert Display.modes(dir, "HDMI-A-2") == []
  end

  test "identify/2 only probes displays without an EDID", %{tmp_dir: dir} do
    connector(dir, "card0-HDMI-A-1", "connected")
    connector(dir, "card0-HDMI-A-2", "connected")
    File.write!(Path.join(dir, "card0-HDMI-A-2/edid"), "known")

    probe = fn ^dir, "HDMI-A-1" -> File.write!(Path.join(dir, "card0-HDMI-A-1/edid"), "new") end
    assert Display.identify(dir, probe) == %{"HDMI-A-1" => "new", "HDMI-A-2" => "known"}
  end

  test "probe/2 only asks for the given connector", %{tmp_dir: dir} do
    connector(dir, "card0-HDMI-A-1", "connected")
    connector(dir, "card0-HDMI-A-2", "connected")

    assert Display.probe(dir, "HDMI-A-1") == :ok
    assert File.read!(Path.join(dir, "card0-HDMI-A-1/status")) == "detect"
    assert File.read!(Path.join(dir, "card0-HDMI-A-2/status")) == "connected\n"
  end

  describe "wait/1" do
    setup do
      Logger.put_module_level(Display, :info)
      on_exit(fn -> Logger.delete_module_level(Display) end)
    end

    test "logs once, however long it takes", %{tmp_dir: dir} do
      log =
        capture_log(fn ->
          waiter = Task.async(fn -> Display.wait(status_dir: dir, interval: 1) end)
          assert Task.yield(waiter, 50) == nil

          connector(dir, "card0-HDMI-A-1", "connected")
          assert Task.await(waiter) == :ok
        end)

      assert [_before, _after] = String.split(log, "No display is connected")
      assert log =~ "Display connected"
    end

    test "says nothing when a display is already connected", %{tmp_dir: dir} do
      connector(dir, "card0-HDMI-A-1", "connected")
      assert capture_log(fn -> assert Display.wait(status_dir: dir) == :ok end) == ""
    end
  end
end
