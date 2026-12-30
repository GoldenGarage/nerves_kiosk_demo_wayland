defmodule KioskDemo.QEMUAccessTest do
  @moduledoc """
  Checks in a virtual machine that `NERVES_KIOSK_PASSWORD` and `NERVES_KIOSK_DEV_PAGES` work. See
  `KioskDemo.QEMUTest` for how to run it. Its files are in `_build/qemu_access_test`.
  """
  use ExUnit.Case, async: false

  alias KioskDemo.QEMU

  @moduletag :qemu
  @moduletag timeout: 180_000

  # Characters that a shell, fwup or the device could misunderstand
  @password ~S(a "b" 'c' $HOME ${x} \n #é=)

  test "only the chosen password works, and developer pages are off" do
    dir = Path.expand("_build/qemu_access_test")
    File.rm_rf!(dir)
    File.mkdir_p!(dir)

    settings = [{"NERVES_KIOSK_PASSWORD", @password}, {"NERVES_KIOSK_DEV_PAGES", "false"}]
    vm = QEMU.start!(dir, settings)
    on_exit(fn -> QEMU.stop(vm) end)

    QEMU.wait_until!(vm, "SSH", fn -> QEMU.login?(vm, @password) end, 20)
    refute QEMU.login?(vm, "kiosk")
    refute QEMU.login?(vm, "")

    assert {200, home} = get(vm, "/")
    refute home =~ "Default password"
    refute home =~ "/gpio"

    for path <- ["/gpio", "/dashboard", "/dev/dashboard/home"],
        do: assert({404, _} = get(vm, path))

    # It can be changed without writing the card again
    QEMU.run_code!(vm, ~s[Nerves.Runtime.KV.put("kiosk_dev_pages", "true")])
    assert {200, _gpio} = get(vm, "/gpio")
  end

  defp get(vm, path) do
    {:ok, _started} = Application.ensure_all_started(:inets)
    url = ~c"http://127.0.0.1:#{vm.web_port}#{path}"
    {:ok, {{_version, status, _reason}, _headers, body}} = :httpc.request(url)
    {status, to_string(body)}
  end
end
