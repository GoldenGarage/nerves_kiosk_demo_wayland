defmodule KioskDemo.QEMUDNSTest do
  @moduledoc """
  Checks in a virtual machine that programs find websites when the first nameservers don't work.
  See `KioskDemo.QEMUTest` for how to run it. Its files are in `_build/qemu_dns_test`.
  """
  use ExUnit.Case, async: false

  alias KioskDemo.QEMU

  @moduletag :qemu
  @moduletag timeout: 180_000

  # Nothing answers on ports 5301 and 5302. The nameserver on port 5300 knows every name.
  @code """
  {:ok, udp} = :gen_udp.open(5300, [:binary, active: false, ip: {127, 0, 0, 1}])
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
  for port <- [5300, 5302, 5301], do: :ok = :inet_db.ins_ns({127, 0, 0, 1}, port)
  bridge = [nameservers: [{{127, 0, 0, 53}, 53}], timeout: 5000]
  IO.inspect(:inet_res.lookup(~c"website.test", :in, :a, bridge), label: "found")
  """

  test "mdns_lite asks every nameserver" do
    dir = Path.expand("_build/qemu_dns_test")
    File.rm_rf!(dir)
    File.mkdir_p!(dir)

    vm = QEMU.start!(dir, [])
    on_exit(fn -> QEMU.stop(vm) end)
    QEMU.wait_until!(vm, "SSH", fn -> QEMU.login?(vm, "kiosk") end, 20)

    assert QEMU.run_code!(vm, @code) =~ "found: [{192, 0, 2, 1}]"
  end
end
