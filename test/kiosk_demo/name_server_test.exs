defmodule KioskDemo.NameServerTest do
  use ExUnit.Case, async: true

  alias KioskDemo.NameServer

  @localhost {127, 0, 0, 1}

  # A nameserver that answers every question with `reply`: an address, a result code, or nothing
  defp nameserver(reply, delay \\ 0) do
    {:ok, udp} = :gen_udp.open(0, [:binary, ip: @localhost, active: false])
    {:ok, port} = :inet.port(udp)
    pid = start_supervised!({Task, fn -> serve(udp, reply, delay) end}, id: port)
    :ok = :gen_udp.controlling_process(udp, pid)
    {@localhost, port}
  end

  defp serve(udp, reply, delay) do
    case :gen_udp.recv(udp, 0) do
      {:ok, {ip, port, packet}} ->
        spawn_link(fn ->
          Process.sleep(delay)
          if reply != nil, do: :gen_udp.send(udp, ip, port, encode(packet, reply))
        end)

        serve(udp, reply, delay)

      {:error, :not_owner} ->
        serve(udp, reply, delay)
    end
  end

  defp encode(packet, reply) do
    {:ok, message} = :inet_dns.decode(packet)
    [question] = :inet_dns.msg(message, :qdlist)
    code = if is_integer(reply), do: reply, else: 0
    header = :inet_dns.make_header(:inet_dns.msg(message, :header), qr: true, rcode: code)
    answers = if is_tuple(reply), do: [record(question, reply)], else: []
    :inet_dns.encode(:inet_dns.make_msg(header: header, qdlist: [question], anlist: answers))
  end

  defp record(question, address) do
    domain = :inet_dns.dns_query(question, :domain)
    :inet_dns.make_rr(domain: domain, type: :a, class: :in, ttl: 1, data: address)
  end

  # A port that refuses, because nothing listens there
  defp refusing(), do: {@localhost, free_port()}

  defp free_port() do
    {:ok, udp} = :gen_udp.open(0, ip: @localhost)
    {:ok, port} = :inet.port(udp)
    :ok = :gen_udp.close(udp)
    port
  end

  defp start(nameservers, local \\ fn _question -> %{answer: [], additional: []} end) do
    port = free_port()
    own = {@localhost, port}

    start_supervised!(
      {NameServer,
       ip: @localhost, port: port, nameservers: fn -> [own | nameservers] end, local: local}
    )

    wait_until_open(port, 100)
    own
  end

  defp wait_until_open(port, tries) when tries > 0 do
    case :gen_tcp.connect(@localhost, port, []) do
      {:ok, socket} ->
        :gen_tcp.close(socket)

      {:error, _reason} ->
        Process.sleep(10)
        wait_until_open(port, tries - 1)
    end
  end

  defp resolve(server, name, opts \\ []) do
    opts = [nameservers: [server], timeout: 5_000, retry: 1] ++ opts
    {time, result} = :timer.tc(fn -> :inet_res.resolve(name, :in, :a, opts) end, :millisecond)

    case result do
      {:ok, message} ->
        {for(rr <- :inet_dns.msg(message, :anlist), do: :inet_dns.rr(rr, :data)), time}

      {:error, {reason, _message}} ->
        {reason, time}

      {:error, reason} ->
        {reason, time}
    end
  end

  test "finds a name that only the last nameserver knows, without waiting for the others" do
    server = start([refusing(), nameserver(nil), nameserver(5), nameserver({192, 0, 2, 1})])
    assert {[{192, 0, 2, 1}], time} = resolve(server, ~c"website.test")
    assert time < 1_000
  end

  test "a nameserver that knows the name wins over one that doesn't" do
    server = start([nameserver(3), nameserver({192, 0, 2, 1}, 50)])
    assert {[{192, 0, 2, 1}], _time} = resolve(server, ~c"website.test")
  end

  test "says soon that a name doesn't exist, even if another nameserver doesn't answer" do
    server = start([nameserver(3), nameserver(nil)])
    assert {:nxdomain, time} = resolve(server, ~c"missing.test")
    assert time < 1_000
  end

  test "reports an error if every nameserver refuses, or if there's none" do
    assert {:servfail, time} = resolve(start([refusing(), nameserver(5)]), ~c"website.test")
    assert time < 1_000
    stop_supervised!(NameServer)
    assert {:servfail, _time} = resolve(start([]), ~c"website.test")
  end

  test "answers many questions at the same time" do
    server = start([nameserver({192, 0, 2, 1}, 300)])

    {time, results} =
      :timer.tc(
        fn ->
          1..50
          |> Task.async_stream(&resolve(server, ~c"website#{&1}.test"), max_concurrency: 50)
          |> Enum.map(fn {:ok, {result, _time}} -> result end)
        end,
        :millisecond
      )

    assert Enum.uniq(results) == [[{192, 0, 2, 1}]]
    # One by one it would take 15 seconds
    assert time < 3_000
  end

  test "only asks the local network about .local names" do
    test = self()

    local = fn question ->
      send(test, {:local, :inet_dns.dns_query(question, :domain)})
      %{answer: [record(question, {192, 0, 2, 9})], additional: []}
    end

    server = start([nameserver({192, 0, 2, 1})], local)
    assert {[{192, 0, 2, 9}], _time} = resolve(server, ~c"Printer.LOCAL")
    assert_received {:local, ~c"Printer.LOCAL"}
    assert {[{192, 0, 2, 1}], _time} = resolve(server, ~c"local.test")
    refute_received {:local, _domain}
  end

  test "a .local name that nobody has doesn't exist" do
    assert {:nxdomain, _time} = resolve(start([nameserver({192, 0, 2, 1})]), ~c"nobody.local")
  end

  test "answers with TCP, for long answers" do
    {:ok, listener} = :gen_tcp.listen(0, [:binary, ip: @localhost, active: false, packet: 2])
    {:ok, port} = :inet.port(listener)

    start_supervised!(
      {Task,
       fn ->
         {:ok, socket} = :gen_tcp.accept(listener)
         {:ok, packet} = :gen_tcp.recv(socket, 0)
         :ok = :gen_tcp.send(socket, encode(packet, {192, 0, 2, 1}))
         :gen_tcp.recv(socket, 0)
       end}
    )

    server = start([{@localhost, port}])
    assert {[{192, 0, 2, 1}], _time} = resolve(server, ~c"website.test", usevc: true)
  end

  @tag :capture_log
  test "keeps working after a packet that isn't a question" do
    {_ip, port} = server = start([nameserver({192, 0, 2, 1})])
    {:ok, udp} = :gen_udp.open(0, [:binary])
    for packet <- ["", "x", <<0::96>>], do: :gen_udp.send(udp, @localhost, port, packet)
    assert {[{192, 0, 2, 1}], _time} = resolve(server, ~c"website.test")
  end
end
