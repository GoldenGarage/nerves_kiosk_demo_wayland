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

  Weston starts to draw each picture 15 ms before the display needs it, instead of 7 ms. A
  Raspberry Pi 400 often didn't finish in 7 ms. Then it missed every second picture, and
  animations ran at 30 instead of 60 frames per second. Moving the mouse hid the problem.

  The file also has the resolution, if it isn't the display's own choice. See
  `KioskDemo.Resolution`.
  """

  # In milliseconds. Weston uses less for displays with more than 60 pictures per second.
  @repaint_window 15

  @doc """
  Return the contents of the file for these connectors and their modes.

  A mode is a name such as `"1920x1080"`, or `nil` for the display's own choice. Weston also
  uses that if it doesn't know the mode.

  Only list the connectors that have a display. Weston would also create a screen for the
  others, and might show the page there.

  ## Examples

      iex> KioskDemo.WestonConfig.render(%{"HDMI-A-2" => nil})
      "[core]\\nrepaint-window=15\\n\\n[output]\\nname=HDMI-A-2\\nforce-on=true\\n"
      iex> KioskDemo.WestonConfig.render(%{"HDMI-A-2" => "1920x1080"})
      "[core]\\nrepaint-window=15\\n\\n[output]\\nname=HDMI-A-2\\nforce-on=true\\nmode=1920x1080\\n"
      iex> KioskDemo.WestonConfig.render(%{})
      "[core]\\nrepaint-window=15\\n"
  """
  @spec render(%{String.t() => String.t() | nil}) :: String.t()
  def render(outputs) do
    core = "[core]\nrepaint-window=#{@repaint_window}\n"

    Enum.join([core | Enum.map(outputs, &output/1)], "\n")
  end

  defp output({connector, mode}) do
    "[output]\nname=#{connector}\nforce-on=true\n" <> if(mode, do: "mode=#{mode}\n", else: "")
  end
end
