defmodule KioskDemo.DisplayMonitorTest do
  use ExUnit.Case, async: true

  alias KioskDemo.DisplayMonitor

  @moduletag :tmp_dir

  @different {:shutdown, :different_display}

  setup %{tmp_dir: dir} do
    set(dir, "HDMI-A-1", "connected", "first")
    {:ok, state} = init(dir, fn _dir, _connector -> :ok end)
    {:ok, state: state}
  end

  defp init(dir, probe) do
    {:ok, state, {:continue, :check}} =
      DisplayMonitor.init(status_dir: dir, interval: 60_000, probe: probe)

    {:ok, check(state, 2)}
  end

  defp set(dir, connector, status, edid) do
    path = Path.join(dir, "card0-" <> connector)
    File.mkdir_p!(path)
    File.write!(Path.join(path, "status"), status <> "\n")
    File.write!(Path.join(path, "edid"), edid)
  end

  # Returns the new state, or the reason for stopping
  defp check(state, times) do
    Enum.reduce_while(1..times, state, fn _time, state ->
      case DisplayMonitor.handle_info(:check, state) do
        {:noreply, state} -> {:cont, state}
        {:stop, reason, _state} -> {:halt, reason}
      end
    end)
  end

  test "ignores the same display coming back", %{tmp_dir: dir, state: state} do
    set(dir, "HDMI-A-1", "disconnected", "")
    state = check(state, 3)
    set(dir, "HDMI-A-1", "connected", "first")
    assert %{known: %{"HDMI-A-1" => "first"}} = check(state, 3)
  end

  test "stops when a different display is connected", %{tmp_dir: dir, state: state} do
    set(dir, "HDMI-A-1", "disconnected", "")
    state = check(state, 2)
    set(dir, "HDMI-A-1", "connected", "second")
    assert check(state, 2) == @different
  end

  test "stops when the display moves to another connector", %{tmp_dir: dir, state: state} do
    set(dir, "HDMI-A-1", "disconnected", "")
    set(dir, "HDMI-A-2", "connected", "first")
    assert check(state, 2) == @different
  end

  test "ignores a change that doesn't last", %{tmp_dir: dir, state: state} do
    set(dir, "HDMI-A-2", "connected", "second")
    state = check(state, 1)
    set(dir, "HDMI-A-2", "disconnected", "")
    assert %{known: %{"HDMI-A-1" => "first"}} = check(state, 3)
  end

  test "asks for an EDID that the kernel doesn't know, but only once", %{tmp_dir: dir} do
    test = self()

    {:ok, state} =
      init(dir, fn _dir, connector ->
        send(test, {:probed, connector})
        set(dir, connector, "connected", "second")
      end)

    refute_received {:probed, _connector}
    set(dir, "HDMI-A-1", "disconnected", "")
    state = check(state, 2)
    set(dir, "HDMI-A-1", "connected", "")
    assert check(state, 2) == @different
    assert_received {:probed, "HDMI-A-1"}
  end

  test "keeps going when a display has no EDID", %{tmp_dir: dir, state: state} do
    set(dir, "HDMI-A-1", "disconnected", "")
    state = check(state, 2)
    set(dir, "HDMI-A-1", "connected", "")
    assert %{known: %{"HDMI-A-1" => "first"}} = check(state, 4)
  end

  test "stops the process, so that the supervisor restarts Weston", %{tmp_dir: dir} do
    Process.flag(:trap_exit, true)
    {:ok, pid} = DisplayMonitor.start_link(status_dir: dir, interval: 5)
    wait_until_known(pid, 200)
    set(dir, "HDMI-A-2", "connected", "second")
    assert_receive {:EXIT, ^pid, @different}, 1_000
  end

  # On a busy computer, the first checks can take longer
  defp wait_until_known(pid, tries) when tries > 0 do
    if :sys.get_state(pid).known == %{"HDMI-A-1" => "first"} do
      :ok
    else
      Process.sleep(10)
      wait_until_known(pid, tries - 1)
    end
  end
end
