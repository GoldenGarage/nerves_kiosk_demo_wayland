defmodule KioskDemo.WiFiReconnectorTest do
  use ExUnit.Case, async: true

  alias KioskDemo.WiFiReconnector

  @moduletag :capture_log

  # Paths of sockets are limited to about 100 characters, so ExUnit's are too long
  setup do
    dir = Path.join(System.tmp_dir!(), "wifi#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf!(dir) end)
    {:ok, dir: dir}
  end

  # Answers like wpa_supplicant, and tells the test about every command. `states` are the answers
  # to STATUS, one after the other. The last one stays.
  defp wpa_supplicant(path, states) do
    test = self()

    start_supervised!(
      {Task,
       fn ->
         {:ok, socket} = :gen_udp.open(0, [:local, :binary, active: false, ip: {:local, path}])
         send(test, :listening)
         serve(socket, states, test)
       end}
    )

    assert_receive :listening
  end

  defp serve(socket, [state | rest] = states, test) do
    {:ok, {from, _port, command}} = :gen_udp.recv(socket, 0)
    send(test, {:command, command})

    {answer, states} =
      case command do
        "STATUS" when state == :silent -> {nil, states}
        "STATUS" -> {status(state), if(rest == [], do: states, else: rest)}
        _other -> {"OK\n", states}
      end

    if answer, do: :ok = :gen_udp.send(socket, from, 0, answer)
    serve(socket, states, test)
  end

  defp status(state), do: "wpa_state=#{state}\nip_address=10.0.0.2\nssid=wpa_state=SCANNING\n"

  defp start(dir, opts \\ []) do
    paths = [control: Path.join(dir, "wlan0"), own: Path.join(dir, "own")]
    start_supervised!({WiFiReconnector, paths ++ Keyword.merge([interval: 20], opts)})
  end

  defp commands(count), do: for(_ <- 1..count, do: assert_receive({:command, _}, 500) |> elem(1))

  test "tries again when WiFi stays disconnected, and repeats that", %{dir: dir} do
    wpa_supplicant(Path.join(dir, "wlan0"), ["DISCONNECTED"])
    start(dir)
    once = ["STATUS", "STATUS", "REASSOCIATE"]
    assert commands(6) == once ++ once
  end

  test "tries again when it only searches", %{dir: dir} do
    wpa_supplicant(Path.join(dir, "wlan0"), ["SCANNING"])
    start(dir)
    assert "REASSOCIATE" in commands(3)
  end

  test "doesn't disturb a connection, or one that's being made", %{dir: dir} do
    states = ~w(COMPLETED DISCONNECTED ASSOCIATING SCANNING 4WAY_HANDSHAKE DISCONNECTED COMPLETED)
    wpa_supplicant(Path.join(dir, "wlan0"), states)
    start(dir)
    assert Enum.uniq(commands(12)) == ["STATUS"]
  end

  test "waits for WiFi that isn't there yet", %{dir: dir} do
    pid = start(dir)
    Process.sleep(100)
    wpa_supplicant(Path.join(dir, "wlan0"), ["DISCONNECTED"])
    assert "REASSOCIATE" in commands(3)
    assert Process.alive?(pid)
  end

  test "keeps working when wpa_supplicant doesn't answer", %{dir: dir} do
    wpa_supplicant(Path.join(dir, "wlan0"), [:silent])
    pid = start(dir)
    assert_receive {:command, "STATUS"}
    assert_receive {:command, "STATUS"}, 3_000
    assert Process.alive?(pid)
    refute_received {:command, "REASSOCIATE"}
  end
end
