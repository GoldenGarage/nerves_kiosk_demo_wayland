defmodule KioskDemo.WiFiReconnector do
  @moduledoc """
  Makes WiFi connect again when `wpa_supplicant` has stopped trying.

  This happens on a Raspberry Pi 400 after the access point rejected a connection with status 16.
  `wpa_supplicant` stays disconnected then, until the device restarts. Without Ethernet, nobody could
  reach the kiosk any more.

  When there's no connection for 30 seconds, this asks `wpa_supplicant` to look for the network
  again, and repeats that. It doesn't disturb a connection that's just being made.

  See https://github.com/raspberrypi/linux/issues/7823 for a similar problem.
  """
  use GenServer

  require Logger

  @type option() ::
          {:control, Path.t()} | {:own, Path.t()} | {:interval, pos_integer()}

  @interval 15_000
  @timeout 2_000

  # There's no connection, and none is being made
  @idle_states ["DISCONNECTED", "SCANNING"]

  @doc """
  `control` is the socket of `wpa_supplicant`. It answers to `own`.
  """
  @spec start_link([option()]) :: GenServer.on_start()
  def start_link(opts), do: GenServer.start_link(__MODULE__, opts)

  @impl GenServer
  def init(opts) do
    state = %{
      control: Keyword.get(opts, :control, "/tmp/vintage_net/wpa_supplicant/wlan0"),
      own: Keyword.get(opts, :own, "/tmp/kiosk_wifi_reconnector"),
      interval: Keyword.get(opts, :interval, @interval),
      idle: 0
    }

    {:ok, schedule(state)}
  end

  @impl GenServer
  def handle_info(:check, state) do
    {:noreply, state |> check() |> schedule()}
  end

  # An answer that came too late
  def handle_info(_other, state), do: {:noreply, state}

  defp schedule(state) do
    Process.send_after(self(), :check, state.interval)
    state
  end

  defp check(state) do
    case request(state, "STATUS") do
      {:ok, status} -> count(state, wpa_state(status) in @idle_states)
      # There's no WiFi, or it's just starting
      {:error, _reason} -> %{state | idle: 0}
    end
  end

  defp count(state, false), do: %{state | idle: 0}
  defp count(%{idle: 0} = state, true), do: %{state | idle: 1}

  defp count(state, true) do
    Logger.info("WiFi has no connection. Trying again.")
    _ = request(state, "REASSOCIATE")
    %{state | idle: 0}
  end

  defp wpa_state(status) do
    case Regex.run(~r/^wpa_state=(\w+)$/m, status) do
      [_line, state] -> state
      nil -> nil
    end
  end

  defp request(state, command) do
    _ = File.rm(state.own)

    options = [:local, :binary, active: false, ip: {:local, state.own}]

    with {:ok, socket} <- :gen_udp.open(0, options) do
      result =
        with :ok <- :gen_udp.send(socket, {:local, state.control}, 0, command),
             {:ok, {_from, _port, answer}} <- :gen_udp.recv(socket, 0, @timeout) do
          {:ok, answer}
        end

      :gen_udp.close(socket)
      _ = File.rm(state.own)
      result
    end
  end
end
