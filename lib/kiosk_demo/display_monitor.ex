defmodule KioskDemo.DisplayMonitor do
  @moduledoc """
  Stops when a different display is connected, so that Weston is restarted.

  `KioskDemo.KioskSupervisor` starts this before Weston and restarts everything that
  comes after it. Weston can then use the new display's resolution, or the other
  connector. The page is loaded again.

  Nothing happens when the display is disconnected, or when the same one comes back.
  """
  use GenServer

  alias KioskDemo.Display

  require Logger

  @type option() ::
          {:status_dir, Path.t()}
          | {:interval, pos_integer()}
          | {:probe, (Path.t(), String.t() -> any())}

  @doc """
  Start monitoring.

  ## Options

    * `:status_dir` - see `KioskDemo.Display`. Required.
    * `:interval` - milliseconds between checks. A change has to last for two checks,
      because a connector can report several changes while a cable is plugged in.
    * `:probe` - replaces `KioskDemo.Display.probe/2`
  """
  @spec start_link([option()]) :: GenServer.on_start()
  def start_link(opts), do: GenServer.start_link(__MODULE__, opts)

  @impl GenServer
  def init(opts) do
    state = %{
      status_dir: Keyword.fetch!(opts, :status_dir),
      interval: Keyword.get(opts, :interval, 1_000),
      probe: Keyword.get(opts, :probe, &Display.probe/2),
      # The displays that Weston uses
      known: %{},
      # The connectors at the previous check, and whether they've been dealt with
      previous: nil,
      settled?: false
    }

    {:ok, state, {:continue, :check}}
  end

  @impl GenServer
  def handle_continue(:check, state), do: check(state)

  @impl GenServer
  def handle_info(:check, state), do: check(state)

  defp check(state) do
    connectors = Map.keys(Display.list(state.status_dir))

    cond do
      connectors != state.previous ->
        schedule(%{state | previous: connectors, settled?: false})

      state.settled? ->
        schedule(state)

      true ->
        compare(%{state | settled?: true}, Display.identify(state.status_dir, state.probe))
    end
  end

  defp compare(state, displays) do
    if Display.different?(state.known, displays) do
      Logger.info("Kiosk: A different display is connected. Restarting Weston.")
      {:stop, {:shutdown, :different_display}, state}
    else
      schedule(%{state | known: Display.merge(state.known, displays)})
    end
  end

  defp schedule(state) do
    _ = Process.send_after(self(), :check, state.interval)
    {:noreply, state}
  end
end
