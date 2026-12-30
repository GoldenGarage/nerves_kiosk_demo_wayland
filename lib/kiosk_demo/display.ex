defmodule KioskDemo.Display do
  @moduledoc """
  Finds out which displays are connected.

  Weston and Cog exit when there's no display. Starting them again and again would fill the
  log, so the kiosk waits for a display instead.

  The kernel has a directory for each connector, such as `/sys/class/drm/card1-HDMI-A-1`. Its
  `status` file says whether there's a display.
  """

  require Logger

  @status_dir "/sys/class/drm"
  @interval 1_000

  @doc """
  Return the names of the connectors that have a display.

  Writeback connectors are left out. They save the picture to memory, and always say that
  they're connected.
  """
  @spec connectors(Path.t()) :: [String.t()]
  def connectors(status_dir \\ @status_dir) do
    for path <- Path.wildcard(Path.join(status_dir, "card*-*")),
        [_card, connector] = path |> Path.basename() |> String.split("-", parts: 2),
        not String.starts_with?(connector, "Writeback-"),
        File.read(Path.join(path, "status")) == {:ok, "connected\n"} do
      connector
    end
  end

  @doc """
  Wait for a display for as long as it takes.

  Logs a message if there's none yet, and another when it's connected.

  ## Options

    * `:status_dir` - the directory with the connectors
    * `:interval` - milliseconds between checks
    * `:log?` - set to `false` to log nothing
  """
  @spec wait(keyword()) :: :ok
  def wait(opts \\ []) do
    status_dir = Keyword.get(opts, :status_dir, @status_dir)
    log? = Keyword.get(opts, :log?, true)

    if connectors(status_dir) == [] do
      if log?, do: Logger.warning("Kiosk: No display is connected. Waiting for one.")
      :ok = poll(status_dir, Keyword.get(opts, :interval, @interval))
      if log?, do: Logger.info("Kiosk: Display connected")
    end

    :ok
  end

  defp poll(status_dir, interval) do
    if connectors(status_dir) == [] do
      Process.sleep(interval)
      poll(status_dir, interval)
    else
      :ok
    end
  end
end
