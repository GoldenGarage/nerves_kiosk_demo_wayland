defmodule KioskDemo.QEMUTest do
  @moduledoc """
  Checks the real firmware in a virtual machine. `mix test` leaves this out. To run it:

      MIX_TARGET=qemu_aarch64 MIX_ENV=prod mix do deps.get + assets.build + firmware
      mix test --only qemu

  Screenshots and the console's output are kept in `_build/qemu_test`.
  """
  use ExUnit.Case, async: false

  alias KioskDemo.QEMU
  alias KioskDemo.QEMU.Screen

  @moduletag :qemu
  @moduletag timeout: 180_000

  setup_all do
    dir = Path.expand("_build/qemu_test")
    File.rm_rf!(dir)
    File.mkdir_p!(dir)

    vm = QEMU.start!(dir)
    on_exit(fn -> QEMU.stop(vm) end)

    wait_for_browser(vm)
    {:ok, vm: vm}
  end

  test "shows the home page, and opens another one", %{vm: vm} do
    QEMU.run_code!(vm, "KioskDemo.home()")
    home = wait_for_page(vm, "home")

    QEMU.run_code!(vm, "KioskDemo.gpio()")

    QEMU.wait_until!(vm, "the GPIO page", fn ->
      gpio = wait_for_page(vm, "gpio")
      Screen.difference(home, gpio) > 0.1 && gpio
    end)
  end

  defp wait_for_browser(vm) do
    QEMU.wait_until!(vm, "the browser", fn ->
      QEMU.run_code!(vm, "IO.inspect(KioskDemo.Cog.ping())") =~ ":ok"
    end)
  end

  # The loading page and a blank screen only have a few colors
  defp wait_for_page(vm, name) do
    QEMU.wait_until!(vm, "a page on the screen", fn ->
      screen = QEMU.screenshot!(vm, name)
      Screen.color_count(screen) > 100 && screen
    end)
  end
end
