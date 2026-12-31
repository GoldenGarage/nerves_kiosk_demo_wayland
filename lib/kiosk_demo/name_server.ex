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

  require Logger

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
  # How long the others may take to find an address after the first one said that there's none
  @grace 200
  # Enough for a page with many websites, and a limit if something goes wrong
  @max_questions 200
  # Before a socket is opened again
  @retry 1_000

  @noerror 0
  @formerr 1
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
      listener(:udp, config),
      listener(:tcp, config)
    ]

    Supervisor.init(children, strategy: :one_for_one)
  end

  defp listener(protocol, config) do
    %{id: protocol, start: {Task, :start_link, [__MODULE__, :listen, [protocol, config]]}}
  end

  # This doesn't crash when a socket has a problem. Too many crashes would stop the whole
  # application, and restart the device. Without this nameserver, programs use the next one.
  @doc false
  @spec listen(:udp | :tcp, map(), term()) :: no_return()
  def listen(protocol, config, last_reason \\ nil) do
    {:error, reason} = open(protocol, config)

    if reason != last_reason do
      Logger.warning("The nameserver tries port #{config.port} again: #{inspect(reason)}")
    end

    Process.sleep(@retry)
    listen(protocol, config, reason)
  end

  defp open(:udp, config) do
    with {:ok, socket} <- :gen_udp.open(config.port, [:binary, ip: config.ip, active: false]) do
      error = receive_udp(socket, config)
      :gen_udp.close(socket)
      error
    end
  end

  # Programs ask again with TCP when an answer is too long for UDP
  defp open(:tcp, config) do
    options = [:binary, ip: config.ip, active: false, packet: 2, reuseaddr: true]

    with {:ok, listener} <- :gen_tcp.listen(config.port, options) do
      error = accept(listener, config)
      :gen_tcp.close(listener)
      error
    end
  end

  defp receive_udp(socket, config) do
    with {:ok, {ip, port, question}} <- :gen_udp.recv(socket, 0) do
      program = {socket, ip, port}
      answer = fn -> send_udp(program, answer(question, :udp, config)) end

      # With an error, programs use the next nameserver right away
      if not match?({:ok, _pid}, start(config, answer)),
        do: send_udp(program, failure(question, @servfail))

      receive_udp(socket, config)
    end
  end

  defp send_udp(_program, nil), do: :ok

  # The program may not wait any more
  defp send_udp({socket, ip, port}, answer) do
    _ = :gen_udp.send(socket, ip, port, answer)
    :ok
  end

  defp accept(listener, config) do
    with {:ok, socket} <- :gen_tcp.accept(listener) do
      # The socket closes with the process that owns it
      start(config, fn -> receive(do: (:owner -> answer_tcp(socket, config))) end)
      |> give_socket(socket)

      accept(listener, config)
    end
  end

  defp give_socket({:ok, pid}, socket) do
    _ = :gen_tcp.controlling_process(socket, pid)
    send(pid, :owner)
  end

  defp give_socket({:error, _full}, socket), do: :gen_tcp.close(socket)

  # The C library asks for the IPv4 and the IPv6 address with one connection
  defp answer_tcp(socket, config) do
    with {:ok, question} <- :gen_tcp.recv(socket, 0, @timeout),
         answer when answer != nil <- answer(question, :tcp, config),
         :ok <- :gen_tcp.send(socket, answer) do
      answer_tcp(socket, config)
    end
  end

  defp start(config, fun), do: Task.Supervisor.start_child(config.tasks, fun)

  defp answer(packet, protocol, config) do
    with <<_id::16, 0::1, _::bitstring>> <- packet,
         {:ok, message} <- :inet_dns.decode(packet),
         [question | _] <- :inet_dns.msg(message, :qdlist) do
      if local?(:inet_dns.dns_query(question, :domain)),
        do: answer_local(message, question, config),
        else: forward(packet, protocol, config.nameservers.())
    else
      _invalid -> failure(packet, @formerr)
    end
  end

  # The question with an error. It isn't decoded, because it may be invalid. Something that isn't
  # a question gets no answer.
  defp failure(<<id::16, 0::1, opcode::4, _::3, _::4, _::4, rest::binary>>, code)
       when byte_size(rest) >= 8,
       do: <<id::16, 1::1, opcode::4, 1::3, 8::4, code::4, rest::binary>>

  defp failure(_packet, _code), do: nil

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

  defp reply(message, code, answer, additional) do
    header =
      :inet_dns.make_header(:inet_dns.msg(message, :header), qr: true, ra: true, rcode: code)

    [header: header, qdlist: :inet_dns.msg(message, :qdlist), anlist: answer, arlist: additional]
    |> :inet_dns.make_msg()
    |> :inet_dns.encode()
  end

  defp forward(packet, protocol, nameservers) do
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
    answer || failure(packet, @servfail)
  end

  # The first nameserver that has an answer wins. The one of another network may not know the
  # name, or know it without an address. If all do, that's better than an error, because an error
  # makes programs ask again.
  defp collect(_ref, 0, _until, best), do: best

  defp collect(ref, count, until, best) do
    receive do
      {^ref, {:found, answer}} ->
        answer

      {^ref, {:empty, answer}} ->
        collect(ref, count - 1, min(until, now() + @grace), answer)

      {^ref, {:missing, answer}} ->
        collect(ref, count - 1, min(until, now() + @grace), best || answer)

      {^ref, _error} ->
        collect(ref, count - 1, until, best)
    after
      max(until - now(), 0) -> best
    end
  end

  defp now(), do: System.monotonic_time(:millisecond)

  # A connected socket only gets packets from that nameserver, and notices when it refuses
  defp ask(:udp, {ip, port}, packet) do
    with {:ok, socket} <- :gen_udp.open(0, [:binary, family(ip), active: false]),
         :ok <- :gen_udp.connect(socket, ip, port),
         :ok <- :gen_udp.send(socket, packet) do
      receive_answer(socket, packet, now() + @timeout)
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

  # An invalid answer can be forged, so the right one may still come
  defp receive_answer(socket, packet, until) do
    with {:ok, {_ip, _port, answer}} <- :gen_udp.recv(socket, 0, max(until - now(), 0)),
         {:error, :invalid} <- check(packet, answer) do
      receive_answer(socket, packet, until)
    end
  end

  defp family(ip) when tuple_size(ip) == 4, do: :inet
  defp family(_ip), do: :inet6

  # The header has the number of the question, some flags, the result, and the number of questions
  # and answers. An answer that was cut off can have none, but makes the program ask with TCP.
  defp check(
         <<id::16, _::binary>>,
         <<id::16, 1::1, _::5, cut::1, _::5, code::4, _::16, count::16, _::binary>> = answer
       ) do
    case code do
      @noerror when count > 0 or cut == 1 -> {:found, answer}
      @noerror -> {:empty, answer}
      @nxdomain -> {:missing, answer}
      _error -> {:error, code}
    end
  end

  defp check(_packet, _answer), do: {:error, :invalid}
end
