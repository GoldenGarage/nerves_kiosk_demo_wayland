defmodule KioskDemo.NameServerTest do
  use ExUnit.Case, async: true

  alias KioskDemo.NameServer

  @localhost {127, 0, 0, 1}

  # A nameserver that answers every question with `reply`: an address, a result code, a function
  # that makes a list of packets, or nothing
  defp nameserver(reply, delay \\ 0, ip \\ @localhost) do
    family = if tuple_size(ip) == 4, do: :inet, else: :inet6
    {:ok, udp} = :gen_udp.open(0, [:binary, family, ip: ip, active: false])
    {:ok, port} = :inet.port(udp)
    pid = start_supervised!({Task, fn -> serve(udp, reply, delay) end}, id: port)
    :ok = :gen_udp.controlling_process(udp, pid)
    {ip, port}
  end

  defp serve(udp, reply, delay) do
    case :gen_udp.recv(udp, 0) do
      {:ok, {ip, port, packet}} ->
        spawn_link(fn ->
          Process.sleep(delay)
          for answer <- answers(packet, reply), do: :gen_udp.send(udp, ip, port, answer)
        end)

        serve(udp, reply, delay)

      {:error, :not_owner} ->
        serve(udp, reply, delay)
    end
  end

  defp answers(_packet, nil), do: []
  defp answers(packet, reply) when is_function(reply), do: reply.(packet)
  defp answers(packet, reply), do: [encode(packet, reply)]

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

  # The server needs the port for UDP and TCP. The system gives ports from 32768 to connections of
  # other tests, so this only looks below.
  defp free_port() do
    port = Enum.random(20_000..32_000)

    with {:ok, udp} <- :gen_udp.open(port, ip: @localhost),
         :ok <- :gen_udp.close(udp),
         {:ok, tcp} <- :gen_tcp.listen(port, ip: @localhost),
         :ok <- :gen_tcp.close(tcp) do
      port
    else
      {:error, _reason} -> free_port()
    end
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

  test "a nameserver with an address wins over one that knows the name without an address" do
    server = start([nameserver(0), nameserver({192, 0, 2, 1}, 50)])
    assert {[{192, 0, 2, 1}], _time} = resolve(server, ~c"website.test")
  end

  test "says that there's no address if a nameserver knows the name, whatever others say" do
    server = start([nameserver(0), nameserver(3, 30), nameserver(5)])
    assert {[], time} = resolve(server, ~c"website.test")
    assert time < 1_000
  end

  test "passes on that an answer was cut off, so that the program asks with TCP" do
    cut = fn <<id::16, _::16, rest::binary>> -> [<<id::16, 0x8380::16, rest::binary>>] end
    {_ip, port} = start([nameserver(cut), nameserver(3)])
    assert <<_::16, 0x8380::16, _::binary>> = ask(port, question(1))
  end

  test "waits for the right answer after invalid and forged ones" do
    forged = fn <<id::16, rest::binary>> = packet ->
      ["", "x", packet, <<id + 1::16, rest::binary>>, encode(packet, {192, 0, 2, 1})]
    end

    assert {[{192, 0, 2, 1}], _time} = resolve(start([nameserver(forged)]), ~c"website.test")
  end

  test "asks nameservers with IPv6 addresses" do
    server = start([nameserver({192, 0, 2, 1}, 0, {0, 0, 0, 0, 0, 0, 0, 1})])
    assert {[{192, 0, 2, 1}], _time} = resolve(server, ~c"website.test")
  end

  test "answers two questions of one TCP connection" do
    {_ip, port} = start([])
    {:ok, tcp} = :gen_tcp.connect(@localhost, port, [:binary, active: false, packet: 2])
    for id <- [1, 2], do: :ok = :gen_tcp.send(tcp, question(id))
    assert {:ok, <<1::16, 1::1, _::11, 2::4, _::binary>>} = :gen_tcp.recv(tcp, 0, 2_000)
    assert {:ok, <<2::16, 1::1, _::11, 2::4, _::binary>>} = :gen_tcp.recv(tcp, 0, 2_000)
  end

  test "reports an error right away if there are too many questions, and works again later" do
    {_ip, port} = start([nameserver(nil)])

    for id <- 1..200, do: spawn_link(fn -> ask(port, question(id)) end)
    Process.sleep(300)

    {time, answer} = :timer.tc(fn -> ask(port, question(999)) end, :millisecond)
    assert <<999::16, 1::1, _::11, 2::4, _::binary>> = answer
    assert time < 500
    {:ok, tcp} = :gen_tcp.connect(@localhost, port, [:binary, active: false, packet: 2])
    assert {:error, :closed} = :gen_tcp.recv(tcp, 0, 1_000)

    Process.sleep(4_000)
    assert Task.Supervisor.children(tasks(port)) == []
  end

  @tag :capture_log
  test "opens its sockets again when they were closed" do
    {_ip, port} = server = start([nameserver({192, 0, 2, 1})])

    closed =
      for socket <- Port.list(),
          {:ok, {@localhost, ^port}} <- [:inet.sockname(socket)],
          Port.info(socket, :name) in [{:name, ~c"udp_inet"}, {:name, ~c"tcp_inet"}],
          do: Port.close(socket)

    assert length(closed) == 2
    Process.sleep(1_200)
    assert {[{192, 0, 2, 1}], _time} = resolve(server, ~c"website.test")
    wait_until_open(port, 100)
  end

  @tag :capture_log
  test "waits for a port that's in use, without crashing" do
    port = free_port()
    {:ok, udp} = :gen_udp.open(port, ip: @localhost)
    {:ok, tcp} = :gen_tcp.listen(port, ip: @localhost)
    parent = start_supervised!(server_spec(port, [nameserver({192, 0, 2, 1})]))
    workers = Supervisor.which_children(parent)
    Process.sleep(2_500)
    assert Supervisor.which_children(parent) == workers

    :gen_udp.close(udp)
    :gen_tcp.close(tcp)
    Process.sleep(1_200)
    assert {[{192, 0, 2, 1}], _time} = resolve({@localhost, port}, ~c"website.test")
    wait_until_open(port, 100)
  end

  test "answers a question that it can't read with an error, and an answer not at all" do
    {_ip, port} = server = start([nameserver({192, 0, 2, 1})])
    {:ok, udp} = :gen_udp.open(0, [:binary, active: false])

    for packet <- ["", "x", <<7::16, 1::1, 0::79>>],
        do: :gen_udp.send(udp, @localhost, port, packet)

    assert {:error, :timeout} = :gen_udp.recv(udp, 0, 300)

    assert <<7::16, 1::1, _::11, 1::4, _::binary>> = ask(port, <<7::16, 0::80>>)
    assert <<7::16, 1::1, _::11, 1::4, _::binary>> = ask(port, <<7::16, 0::16, 9::16, 0::48>>)
    assert {[{192, 0, 2, 1}], _time} = resolve(server, ~c"website.test")
  end

  defp question(id) do
    header = :inet_dns.make_header(id: id, rd: true)
    question = :inet_dns.make_dns_query(domain: ~c"website.test", type: :a, class: :in)
    :inet_dns.encode(:inet_dns.make_msg(header: header, qdlist: [question]))
  end

  defp ask(port, packet) do
    {:ok, udp} = :gen_udp.open(0, [:binary, active: false])
    :ok = :gen_udp.send(udp, @localhost, port, packet)
    {:ok, {_ip, _port, answer}} = :gen_udp.recv(udp, 0, 6_000)
    :ok = :gen_udp.close(udp)
    answer
  end

  defp tasks(port), do: :"#{NameServer}.Tasks#{port}"

  defp server_spec(port, nameservers) do
    local = fn _question -> %{answer: [], additional: []} end
    {NameServer, ip: @localhost, port: port, nameservers: fn -> nameservers end, local: local}
  end
end
