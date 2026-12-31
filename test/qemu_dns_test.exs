defmodule KioskDemo.QEMUDNSTest do
  @moduledoc """
  Checks in a virtual machine that programs find websites when the first nameservers don't work.
  See `KioskDemo.QEMUTest` for how to run it. Its files are in `_build/qemu_dns_test`.
  """
  use ExUnit.Case, async: false

  alias KioskDemo.QEMU

  @moduletag :qemu
  @moduletag timeout: 180_000

  # Nothing answers at 127.0.0.2 and 127.0.0.3. The nameserver at 127.0.0.4 knows every name.
  @code ~S"""
  {:ok, udp} = :gen_udp.open(53, [:binary, active: false, ip: {127, 0, 0, 4}])
  server = spawn(fn ->
    receive do: (:go -> :ok)
    Stream.repeatedly(fn ->
      {:ok, {ip, port, packet}} = :gen_udp.recv(udp, 0)
      {:ok, query} = :inet_dns.decode(packet)
      [question] = :inet_dns.msg(query, :qdlist)
      answer = :inet_dns.make_rr(domain: :inet_dns.dns_query(question, :domain), type: :a, class: :in, ttl: 1, data: {192, 0, 2, 1})
      header = :inet_dns.make_header(:inet_dns.msg(query, :header), qr: true)
      reply = :inet_dns.make_msg(header: header, qdlist: [question], anlist: [answer])
      :gen_udp.send(udp, ip, port, :inet_dns.encode(reply))
    end) |> Stream.run()
  end)
  :ok = :gen_udp.controlling_process(udp, server)
  send(server, :go)
  servers = for n <- [53, 2, 3, 4], do: %{address: {127, 0, 0, n}, from: ["eth0"]}
  PropertyTable.put(VintageNet, ["name_servers"], servers)
  bridge = [nameservers: [{{127, 0, 0, 53}, 53}], timeout: 5000]
  IO.inspect(:inet_res.lookup(~c"website.test", :in, :a, bridge), label: "found")

  # More questions than can be answered one by one in this time
  lookup = fn n -> :inet_res.lookup(~c"website#{n}.test", :in, :a, bridge) end
  {time, found} = :timer.tc(fn -> 1..50 |> Task.async_stream(lookup, max_concurrency: 50, timeout: 60_000) |> Enum.count(&(&1 == {:ok, [{192, 0, 2, 1}]})) end)
  IO.puts("#{found} of 50, fast: #{time < 3_000_000}")
  {:ok, host} = :inet.gethostname()
  {:ok, {:hostent, _, _, :inet, 4, [_ | _]}} = :inet_gethost_native.gethostbyname(host ++ ~c".local", :inet)
  IO.puts("local name found")
  """

  test "names are found with every nameserver, many at once, and on the local network" do
    dir = Path.expand("_build/qemu_dns_test")
    File.rm_rf!(dir)
    File.mkdir_p!(dir)

    vm = QEMU.start!(dir, [])
    on_exit(fn -> QEMU.stop(vm) end)
    QEMU.wait_until!(vm, "SSH", fn -> QEMU.login?(vm, "kiosk") end, 20)

    output = QEMU.run_code!(vm, @code)
    assert output =~ "found: [{192, 0, 2, 1}]"
    assert output =~ "50 of 50, fast: true"
    assert output =~ "local name found"
  end
end
