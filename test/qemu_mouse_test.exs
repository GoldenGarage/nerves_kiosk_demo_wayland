defmodule KioskDemo.QEMUMouseTest do
  @moduledoc """
  Checks in a virtual machine that the mouse works with Wayland. See `KioskDemo.QEMUTest` for
  how to run it. Its files are in `_build/qemu_mouse_test`.
  """
  use ExUnit.Case, async: false

  alias KioskDemo.QEMU
  alias KioskDemo.QEMU.Screen

  @moduletag :qemu
  @moduletag timeout: 180_000

  # The button "Open GPIO Control" on the home page
  @button {909, 590}

  test "a click opens another page" do
    dir = Path.expand("_build/qemu_mouse_test")
    File.rm_rf!(dir)
    File.mkdir_p!(dir)

    settings = [{"NERVES_KIOSK_PLATFORM", "wayland"}, {"NERVES_KIOSK_DEV_PAGES", "true"}]
    vm = QEMU.start!(dir, settings)
    on_exit(fn -> QEMU.stop(vm) end)

    home =
      QEMU.wait_until!(vm, "the home page", fn ->
        screen = QEMU.screenshot!(vm, "home")
        Screen.color_count(screen) > 100 && screen
      end)

    {x, y} = @button
    :ok = QEMU.click!(vm, x, y)

    QEMU.wait_until!(vm, "the GPIO page", fn ->
      Screen.difference(home, QEMU.screenshot!(vm, "gpio")) > 0.1 && open_pages(vm) =~ "GPIOLive"
    end)
  end

  defp open_pages(vm) do
    QEMU.run_code!(vm, "IO.inspect(Phoenix.LiveView.Debug.list_liveviews())")
  end
end
