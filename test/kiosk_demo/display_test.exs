defmodule KioskDemo.DisplayTest do
  # Not async because it checks everything that's logged
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias KioskDemo.Display

  @moduletag :tmp_dir

  defp connector(dir, name, status) do
    path = Path.join(dir, name)
    File.mkdir_p!(path)
    File.write!(Path.join(path, "status"), status <> "\n")
  end

  test "connectors/1 finds displays, but not the writeback connector", %{tmp_dir: dir} do
    assert Display.connectors(Path.join(dir, "missing")) == []

    connector(dir, "card1-HDMI-A-1", "disconnected")
    connector(dir, "card1-Writeback-1", "connected")
    assert Display.connectors(dir) == []

    connector(dir, "card1-HDMI-A-2", "connected")
    assert Display.connectors(dir) == ["HDMI-A-2"]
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
