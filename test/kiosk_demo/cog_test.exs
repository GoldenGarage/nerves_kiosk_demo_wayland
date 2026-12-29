defmodule KioskDemo.CogTest do
  # Changes the environment and uses the :dbus library's global processes
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias KioskDemo.Cog

  @variable "DBUS_SESSION_BUS_ADDRESS"

  setup do
    previous = System.get_env(@variable)
    System.put_env(@variable, "unix:path=/nonexistent/kiosk_demo_test_bus")

    on_exit(fn ->
      if previous, do: System.put_env(@variable, previous), else: System.delete_env(@variable)
    end)
  end

  test "returns an error instead of stopping the caller when D-Bus isn't running" do
    capture_log(fn ->
      {pid, monitor} = spawn_monitor(fn -> exit({:returned, Cog.reload()}) end)
      assert_receive {:DOWN, ^monitor, :process, ^pid, reason}, 5_000
      assert {:returned, {:error, _reason}} = reason
    end)
  end

  test "starts the :dbus library again after it gave up" do
    capture_log(fn ->
      :ok = Application.stop(:dbus)
      assert {:error, _reason} = Cog.reload()
      assert List.keymember?(Application.started_applications(), :dbus, 0)
    end)
  end
end
