defmodule KioskDemo.QEMUAccessTest do
  @moduledoc """
  Checks in a virtual machine that `NERVES_KIOSK_PASSWORD`, `NERVES_KIOSK_DEV_PAGES` and
  `NERVES_KIOSK_DISTRIBUTION` work. See `KioskDemo.QEMUTest` for how to run it. Its files are in
  `_build/qemu_access_test`.
  """
  use ExUnit.Case, async: false

  alias KioskDemo.QEMU

  @moduletag :qemu
  @moduletag timeout: 180_000

  # Characters that a shell, fwup or the device could misunderstand
  @password ~S(a "b" 'c' $HOME ${x} \n #é=)

  @epmd "IO.inspect({Node.alive?(), elem(:gen_tcp.connect({127, 0, 0, 1}, 4369, []), 0)})"

  test "only the chosen password works, and there's no other access" do
    dir = Path.expand("_build/qemu_access_test")
    File.rm_rf!(dir)
    File.mkdir_p!(dir)

    # Developer pages are off by default
    vm = QEMU.start!(dir, [{"NERVES_KIOSK_PASSWORD", @password}])
    on_exit(fn -> QEMU.stop(vm) end)

    QEMU.wait_until!(vm, "SSH", fn -> QEMU.login?(vm, @password) end, 20)
    refute QEMU.login?(vm, "kiosk")
    refute QEMU.login?(vm, "")

    assert {200, home} = get(vm, "/")
    refute home =~ "Default password"
    refute home =~ "/gpio"

    for path <- ["/gpio", "/dashboard", "/dev/dashboard/home"],
        do: assert({404, _} = get(vm, path))

    # Other Erlang nodes can't connect
    assert QEMU.run_code!(vm, @epmd) =~ "{false, :error}"

    # It can be changed without writing the card again
    QEMU.run_code!(vm, ~s[Nerves.Runtime.KV.put("kiosk_dev_pages", "true")])
    assert {200, _gpio} = get(vm, "/gpio")

    # What the application does when it starts
    QEMU.run_code!(vm, ~s[Nerves.Runtime.KV.put("kiosk_distribution", "true")])

    QEMU.run_code!(vm, """
    for spec <- KioskDemo.Distribution.child_specs() do
      {:ok, _pid} = Supervisor.start_child(KioskDemo.Supervisor, Supervisor.child_spec(spec, id: :test))
    end
    """)

    QEMU.wait_until!(vm, "the distribution", fn ->
      QEMU.run_code!(vm, @epmd) =~ "{true, :ok}"
    end)

    cookie = QEMU.run_code!(vm, "IO.puts(Node.get_cookie())")
    refute cookie =~ "nerves_is_awesome"
    assert cookie =~ ~r/[\w-]{86}/
  end

  defp get(vm, path) do
    {:ok, _started} = Application.ensure_all_started(:inets)
    url = ~c"http://127.0.0.1:#{vm.web_port}#{path}"
    {:ok, {{_version, status, _reason}, _headers, body}} = :httpc.request(url)
    {status, to_string(body)}
  end
end
