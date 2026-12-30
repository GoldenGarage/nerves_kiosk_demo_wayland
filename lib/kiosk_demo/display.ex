defmodule KioskDemo.Display do
  @moduledoc """
  Finds out which displays are connected.

  Weston and Cog exit when there's no display. Starting them again and again would fill the
  log, so the kiosk waits for a display instead.

  The kernel has a directory for each connector, such as `/sys/class/drm/card1-HDMI-A-1`. Its
  `status` file says whether there's a display, and its `edid` file has the display's
  description of itself.
  """

  require Logger

  @status_dir "/sys/class/drm"
  @interval 1_000

  @typedoc """
  Connected displays, as connector names with EDIDs. An EDID that isn't known is empty.
  """
  @type displays() :: %{String.t() => binary()}

  @doc """
  Return the directory with the connectors.
  """
  @spec status_dir() :: Path.t()
  def status_dir(), do: @status_dir

  @doc """
  Return the connected displays.

  Writeback connectors are left out. They save the picture to memory, and always say that
  they're connected.
  """
  @spec list(Path.t()) :: displays()
  def list(status_dir) do
    for path <- Path.wildcard(Path.join(status_dir, "card*-*")),
        [_card, connector] = path |> Path.basename() |> String.split("-", parts: 2),
        not String.starts_with?(connector, "Writeback-"),
        File.read(Path.join(path, "status")) == {:ok, "connected\n"},
        into: %{} do
      {connector, edid(path)}
    end
  end

  defp edid(path) do
    case File.read(Path.join(path, "edid")) do
      {:ok, edid} -> edid
      {:error, _reason} -> ""
    end
  end

  @doc """
  Return the names of the modes that a connector's display supports, such as
  `"1920x1080"`. The display's own choice comes first.
  """
  @spec modes(Path.t(), String.t()) :: [String.t()]
  def modes(status_dir, connector) do
    [status_dir, "card*-#{connector}", "modes"]
    |> Path.join()
    |> Path.wildcard()
    |> Enum.flat_map(&(&1 |> File.read!() |> String.split("\n", trim: true)))
  end

  @doc """
  Ask the kernel to look at a connector again, which updates the EDID.
  """
  @spec probe(Path.t(), String.t()) :: :ok
  def probe(status_dir, connector) do
    [status_dir, "card*-#{connector}", "status"]
    |> Path.join()
    |> Path.wildcard()
    |> Enum.each(&File.write(&1, "detect"))
  end

  @doc """
  Like `list/1`, but asks the kernel again about displays whose EDID isn't known.

  That's often the case after a cable is plugged in. `probe` replaces `probe/2`.
  """
  @spec identify(Path.t(), (Path.t(), String.t() -> any())) :: displays()
  def identify(status_dir, probe \\ &probe/2) do
    for {connector, ""} <- list(status_dir), do: probe.(status_dir, connector)
    list(status_dir)
  end

  @doc """
  Check whether `current` has other displays than `known`, or on other connectors.

  It's not a difference if nothing is connected or an EDID isn't known.

  ## Examples

      iex> KioskDemo.Display.different?(%{"HDMI-A-1" => "a"}, %{"HDMI-A-1" => "b"})
      true
      iex> KioskDemo.Display.different?(%{"HDMI-A-1" => "a"}, %{"HDMI-A-2" => "a"})
      true
      iex> KioskDemo.Display.different?(%{"HDMI-A-1" => "a"}, %{"HDMI-A-1" => ""})
      false
      iex> KioskDemo.Display.different?(%{"HDMI-A-1" => "a"}, %{})
      false
  """
  @spec different?(displays(), displays()) :: boolean()
  def different?(known, current) when known == %{} or current == %{}, do: false

  def different?(known, current) do
    Map.keys(known) != Map.keys(current) or
      Enum.any?(current, fn {connector, edid} ->
        edid != "" and known[connector] not in ["", edid]
      end)
  end

  @doc """
  Add what `current` says to `known`, without forgetting anything.

  ## Examples

      iex> KioskDemo.Display.merge(%{"HDMI-A-1" => "a"}, %{"HDMI-A-1" => ""})
      %{"HDMI-A-1" => "a"}
      iex> KioskDemo.Display.merge(%{"HDMI-A-1" => ""}, %{"HDMI-A-1" => "a"})
      %{"HDMI-A-1" => "a"}
  """
  @spec merge(displays(), displays()) :: displays()
  def merge(known, current) do
    Map.merge(known, current, fn
      _connector, edid, "" -> edid
      _connector, _known, edid -> edid
    end)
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

    if list(status_dir) == %{} do
      if log?, do: Logger.warning("Kiosk: No display is connected. Waiting for one.")
      :ok = poll(status_dir, Keyword.get(opts, :interval, @interval))
      if log?, do: Logger.info("Kiosk: Display connected")
    end

    :ok
  end

  defp poll(status_dir, interval) do
    if list(status_dir) == %{} do
      Process.sleep(interval)
      poll(status_dir, interval)
    else
      :ok
    end
  end
end
