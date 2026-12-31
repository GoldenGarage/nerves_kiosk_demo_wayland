defmodule KioskDemo.NameServer do
  @moduledoc """
  Finds the addresses of websites and of `.local` names for the browser and other programs.

  The C library only tries the first three nameservers of `/etc/resolv.conf`. With more than one
  network, the only one that works can be the fourth. So this one is the first, and asks all others.

  It's used instead of the DNS bridge of `mdns_lite`. That one answers one question at a time and
  asks the local network about every name first, which takes half a second. When programs ask
  faster than that, for example because they ask again after a timeout, it never catches up.

  Names that end in `.local` go to `mdns_lite`. Everything else goes to all nameservers at once.
  """
  use Supervisor

  @type nameserver() :: {:inet.ip_address(), :inet.port_number()}
  @typedoc """
  `nameservers` returns the nameservers that are known now, and `local` answers questions about
  `.local` names. The others are for tests.
  """
  @type option() ::
          {:ip, :inet.ip4_address()}
          | {:port, :inet.port_number()}
          | {:nameservers, (-> [nameserver()])}
          | {:local, (tuple() -> %{answer: [tuple()], additional: [tuple()]})}

  # The C library waits for 5 seconds
  @timeout 4_000
  # How long another nameserver may take to know a name after the first one didn't
  @grace 200
  # Enough for a page with many websites, and a limit if something goes wrong
  @max_questions 200

  @noerror 0
  @servfail 2
  @nxdomain 3

  @spec start_link([option()]) :: Supervisor.on_start()
  def start_link(opts), do: Supervisor.start_link(__MODULE__, opts)

  @impl Supervisor
  def init(opts) do
    ip = Keyword.get(opts, :ip, {127, 0, 0, 53})
    port = Keyword.get(opts, :port, 53)
    all = Keyword.fetch!(opts, :nameservers)

    config = %{
      ip: ip,
      port: port,
      nameservers: fn -> all.() |> Enum.uniq() |> List.delete({ip, port}) end,
      local: Keyword.fetch!(opts, :local),
      tasks: :"#{__MODULE__}.Tasks#{port}"
    }

    children = [
      {Task.Supervisor, name: config.tasks, max_children: @max_questions},
      listener(:udp, fn -> listen_udp(config) end),
      listener(:tcp, fn -> listen_tcp(config) end)
    ]

    Supervisor.init(children, strategy: :one_for_one)
  end

  defp listener(id, fun), do: Supervisor.child_spec({Task, fun}, id: id, restart: :permanent)

  defp listen_udp(config) do
    {:ok, socket} = :gen_udp.open(config.port, [:binary, ip: config.ip, active: false])
    receive_udp(socket, config)
  end

  defp receive_udp(socket, config) do
    # Errors are about earlier answers that a program didn't wait for
    _ =
      with {:ok, {ip, port, question}} <- :gen_udp.recv(socket, 0) do
        start(config, fn ->
          :gen_udp.send(socket, ip, port, answer(question, :udp, config))
        end)
      end

    receive_udp(socket, config)
  end

  # Programs ask again with TCP when an answer is too long for UDP
  defp listen_tcp(config) do
    options = [:binary, ip: config.ip, active: false, packet: 2, reuseaddr: true]
    {:ok, listener} = :gen_tcp.listen(config.port, options)
    accept(listener, config)
  end

  defp accept(listener, config) do
    {:ok, socket} = :gen_tcp.accept(listener)

    # The socket closes with the process that owns it
    start(config, fn ->
      receive do: (:owner -> :ok)

      with {:ok, question} <- :gen_tcp.recv(socket, 0, @timeout) do
        :gen_tcp.send(socket, answer(question, :tcp, config))
      end
    end)
    |> case do
      {:ok, pid} ->
        _ = :gen_tcp.controlling_process(socket, pid)
        send(pid, :owner)

      _error ->
        :gen_tcp.close(socket)
    end

    accept(listener, config)
  end

  # Without a free place, the program gets no answer and asks again
  defp start(config, fun), do: Task.Supervisor.start_child(config.tasks, fun)

  defp answer(packet, protocol, config) do
    {:ok, message} = :inet_dns.decode(packet)
    [question | _] = :inet_dns.msg(message, :qdlist)

    if local?(:inet_dns.dns_query(question, :domain)),
      do: answer_local(message, question, config),
      else: forward(packet, message, protocol, config.nameservers.())
  end

  defp local?(domain) do
    domain
    |> to_string()
    |> String.downcase()
    |> String.trim_trailing(".")
    |> String.ends_with?(".local")
  end

  defp answer_local(message, question, config) do
    %{answer: answer, additional: additional} = config.local.(question)
    code = if answer == [], do: @nxdomain, else: @noerror
    reply(message, code, visible(answer), visible(additional))
  end

  # Multicast records have a flag that other programs don't know
  defp visible(records), do: Enum.map(records, &:inet_dns.make_rr(&1, func: false))

  defp reply(message, code, answer \\ [], additional \\ []) do
    header =
      :inet_dns.make_header(:inet_dns.msg(message, :header), qr: true, ra: true, rcode: code)

    [header: header, qdlist: :inet_dns.msg(message, :qdlist), anlist: answer, arlist: additional]
    |> :inet_dns.make_msg()
    |> :inet_dns.encode()
  end

  defp forward(packet, message, protocol, nameservers) do
    parent = self()
    ref = make_ref()

    pids =
      for nameserver <- nameservers do
        spawn_link(fn -> send(parent, {ref, ask(protocol, nameserver, packet)}) end)
      end

    answer = collect(ref, length(pids), now() + @timeout, nil)
    # Don't wait for the slower ones
    Enum.each(pids, &Process.unlink/1)
    Enum.each(pids, &Process.exit(&1, :kill))
    answer || reply(message, @servfail)
  end

  # The first nameserver that knows the name wins. If none does, "doesn't exist" is better than
  # an error, because an error makes programs ask again.
  defp collect(_ref, 0, _until, best), do: best

  defp collect(ref, count, until, best) do
    receive do
      {^ref, {@noerror, answer}} -> answer
      {^ref, {@nxdomain, answer}} -> collect(ref, count - 1, min(until, now() + @grace), answer)
      {^ref, _error} -> collect(ref, count - 1, until, best)
    after
      max(until - now(), 0) -> best
    end
  end

  defp now(), do: System.monotonic_time(:millisecond)

  # A connected socket only gets packets from that nameserver, and notices when it refuses
  defp ask(:udp, {ip, port}, packet) do
    with {:ok, socket} <- :gen_udp.open(0, [:binary, family(ip), active: false]),
         :ok <- :gen_udp.connect(socket, ip, port),
         :ok <- :gen_udp.send(socket, packet),
         {:ok, {_ip, _port, answer}} <- :gen_udp.recv(socket, 0, @timeout) do
      check(packet, answer)
    end
  end

  defp ask(:tcp, {ip, port}, packet) do
    options = [:binary, family(ip), active: false, packet: 2]

    with {:ok, socket} <- :gen_tcp.connect(ip, port, options, @timeout),
         :ok <- :gen_tcp.send(socket, packet),
         {:ok, answer} <- :gen_tcp.recv(socket, 0, @timeout) do
      check(packet, answer)
    end
  end

  defp family(ip) when tuple_size(ip) == 4, do: :inet
  defp family(_ip), do: :inet6

  # The header starts with the number of the question, and has the result in the last 4 bits
  defp check(<<id::16, _::binary>>, <<id::16, 1::1, _::11, code::4, _::binary>> = answer),
    do: {code, answer}

  defp check(_packet, _answer), do: {:error, :invalid}
end
