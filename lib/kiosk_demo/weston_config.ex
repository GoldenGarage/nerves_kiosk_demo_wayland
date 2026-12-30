defmodule KioskDemo.WestonConfig do
  @moduledoc """
  Weston's configuration file.

  It keeps the screen on while the display's cable is unplugged. Otherwise, Weston removes the
  screen and creates a new one when the display is back. Weston 15 has two bugs that crash it
  after that, which would load the page again:

    * The mouse pointer is visible when the display is connected. Weston only has room for 32
      planes, the images that the hardware can show by itself, but the Raspberry Pi 4 has 60.
      It confuses the pointer's plane with another one.
    * The user clicks. The kiosk shell doesn't know which screen the page is on anymore.

  The disadvantage is that Weston doesn't adapt to a different display.
  `KioskDemo.DisplayMonitor` restarts it in that case.
  """

  @doc """
  Return the contents of the file for these connectors.

  Only list the connectors that have a display. Weston would also create a screen for the
  others, and might show the page there.

  ## Examples

      iex> KioskDemo.WestonConfig.render(["HDMI-A-2"])
      "[output]\\nname=HDMI-A-2\\nforce-on=true\\n"
      iex> KioskDemo.WestonConfig.render([])
      ""
  """
  @spec render([String.t()]) :: String.t()
  def render(connectors) do
    Enum.map_join(connectors, "\n", &"[output]\nname=#{&1}\nforce-on=true\n")
  end
end
