defmodule KioskDemo.QEMUAccessTest do
  @moduledoc """
  Checks in a virtual machine that `NERVES_KIOSK_PASSWORD`, `NERVES_KIOSK_SSH_KEY`, `NERVES_KIOSK_DEV_PAGES`,
  `NERVES_KIOSK_DISTRIBUTION` and `NERVES_KIOSK_LAN_ACCESS` work. See `KioskDemo.QEMUTest` for how to run it. Its files are in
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
    vm = start([{"NERVES_KIOSK_PASSWORD", @password}])
    refute QEMU.login?(vm, "kiosk")
    refute QEMU.login?(vm, "")

    assert {:error, _reason} = get_from_network(vm, "/")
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

  test "the network can open the pages if that's turned on" do
    vm = start([{"NERVES_KIOSK_LAN_ACCESS", "true"}])
    assert {200, home} = get_from_network(vm, "/")
    assert home =~ "Default password"
  end

  test "other websites can't connect to LiveView" do
    vm = start([])
    assert {101, _} = get(vm, "/live/websocket?vsn=2.0.0", upgrade("http://localhost:4000"))
    assert {403, _} = get(vm, "/live/websocket?vsn=2.0.0", upgrade("https://example.com"))
  end

  test "a chosen key works, and no password does" do
    [first, second, other] = for name <- ["first", "second", "other"], do: create_key(name)
    keys = File.read!(first <> "/id_ed25519.pub") <> File.read!(second <> "/id_ed25519.pub")
    vm = start([{"NERVES_KIOSK_SSH_KEY", keys}], key_login(first))

    assert QEMU.login?(vm, key_login(second))
    refute QEMU.login?(vm, key_login(other))
    refute QEMU.login?(vm, "kiosk")
    refute QEMU.login?(vm, "")
    assert {200, home} = get(vm, "/")
    refute home =~ "Default password"
  end

  test "a key and a password both work if both are chosen" do
    key = create_key("first")
    public_key = File.read!(key <> "/id_ed25519.pub")
    settings = [{"NERVES_KIOSK_SSH_KEY", public_key}, {"NERVES_KIOSK_PASSWORD", @password}]
    vm = start(settings)

    assert QEMU.login?(vm, @password)
    assert QEMU.login?(vm, key_login(key))
    refute QEMU.login?(vm, "kiosk")
  end

  test "error pages don't show the source code" do
    vm = start([])
    assert {404, page} = get(vm, "/does-not-exist")
    assert page =~ "This page doesn&#39;t exist."
    refute page =~ "KioskDemoWeb"
  end

  defp create_key(name) do
    dir = Path.expand("_build/qemu_access_keys/#{name}")
    File.rm_rf!(dir)
    File.mkdir_p!(dir)
    file = Path.join(dir, "id_ed25519")
    {_, 0} = System.cmd("ssh-keygen", ["-q", "-t", "ed25519", "-N", "", "-C", name, "-f", file])
    dir
  end

  defp key_login(dir), do: [user_dir: String.to_charlist(dir), auth_methods: ~c"publickey"]

  defp start(settings, login \\ nil) do
    dir = Path.expand("_build/qemu_access_test")
    File.rm_rf!(dir)
    File.mkdir_p!(dir)

    vm = QEMU.start!(dir, settings, login)
    on_exit(fn -> QEMU.stop(vm) end)
    vm
  end

  defp upgrade(origin) do
    "origin: #{origin}\r\nconnection: upgrade\r\nupgrade: websocket\r\n" <>
      "sec-websocket-version: 13\r\nsec-websocket-key: dGhlIHNhbXBsZSBub25jZQ==\r\n"
  end

  # Like the kiosk's own browser, from inside the virtual machine
  defp get(vm, path, headers \\ "connection: close\r\n") do
    request = "GET #{path} HTTP/1.1\r\nhost: localhost:4000\r\n#{headers}\r\n"

    answer =
      QEMU.run_code!(vm, """
      {:ok, socket} = :gen_tcp.connect({127, 0, 0, 1}, 4000, [:binary, active: false])
      :ok = :gen_tcp.send(socket, #{inspect(request)})
      read = fn read, acc ->
        case :gen_tcp.recv(socket, 0, 3000) do
          {:ok, data} -> read.(read, acc <> data)
          {:error, _closed_or_timeout} -> acc
        end
      end
      # SSH can't transfer every character
      IO.puts("answer: " <> Base.encode64(read.(read, "")) <> ".")
      """)

    [_all, encoded] = Regex.run(~r"answer: (.*)\.", answer)
    answer = Base.decode64!(encoded)
    [_all, status] = Regex.run(~r"HTTP/1.1 (\d+)", answer)
    {String.to_integer(status), answer}
  end

  defp get_from_network(vm, path) do
    {:ok, _started} = Application.ensure_all_started(:inets)

    case :httpc.request(~c"http://127.0.0.1:#{vm.web_port}#{path}") do
      {:ok, {{_version, status, _reason}, _headers, body}} -> {status, to_string(body)}
      {:error, reason} -> {:error, reason}
    end
  end
end
