defmodule Mix.Tasks.Kiosk.Timezone do
  @shortdoc "Choose the timezone for mix burn"
  @moduledoc """
  Sets `NERVES_KIOSK_TIMEZONE` to the timezone of this computer, if it isn't set.

  `mix burn` runs this first.
  """
  use Mix.Task

  alias KioskDemo.Settings

  @zoneinfo "/usr/share/zoneinfo"

  @impl Mix.Task
  def run(_args) do
    case String.trim(System.get_env("NERVES_KIOSK_TIMEZONE", "")) do
      "" -> use_this_computers()
      name -> check!(name)
    end
  end

  defp use_this_computers() do
    case find() do
      nil ->
        Mix.shell().info("""
        This computer's timezone wasn't found, so the kiosk uses UTC. To choose another one:
        export NERVES_KIOSK_TIMEZONE=America/Los_Angeles
        """)

      name ->
        System.put_env("NERVES_KIOSK_TIMEZONE", name)
        Mix.shell().info("Timezone: #{name}, from this computer")
    end
  end

  # A mistake would only be noticed on the device
  defp check!(name) do
    if not Settings.timezone_name?(name) or
         (File.dir?(@zoneinfo) and not File.regular?(Path.join(@zoneinfo, name))) do
      Mix.raise(
        "NERVES_KIOSK_TIMEZONE isn't a timezone: #{inspect(name)}. Try America/Los_Angeles."
      )
    end

    Mix.shell().info("Timezone: #{name}")
  end

  @doc """
  Return the name of this computer's timezone, or `nil` if it isn't known.

  It's in the variable `TZ`, or in the link `/etc/localtime` on Linux and macOS, or in
  `/etc/timezone` on some Linux systems.
  """
  @spec find(String.t() | nil, Path.t()) :: String.t() | nil
  def find(tz \\ System.get_env("TZ"), etc \\ "/etc") do
    [
      fn -> String.trim_leading(tz || "", ":") end,
      fn -> link(Path.join(etc, "localtime")) end,
      fn -> read(Path.join(etc, "timezone")) end
    ]
    |> Stream.map(& &1.())
    |> Enum.find(&Settings.timezone_name?/1)
  end

  # The link goes to a file such as /usr/share/zoneinfo/America/Los_Angeles
  defp link(path) do
    with {:ok, target} <- File.read_link(path),
         [_folder, name] <- String.split(target, "zoneinfo/", parts: 2) do
      name
    else
      _other -> ""
    end
  end

  defp read(path) do
    case File.read(path) do
      {:ok, text} -> String.trim(text)
      {:error, _reason} -> ""
    end
  end
end
