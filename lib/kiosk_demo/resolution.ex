defmodule KioskDemo.Resolution do
  @moduledoc """
  Chooses a lower resolution for displays that have more pixels than a kiosk needs.

  With its default settings, a Raspberry Pi 4 only shows 30 frames per second on a 4K
  television. It also has to draw four times as many pixels as in 1920x1080, and text and
  buttons are tiny.
  """

  @typedoc "Width and height, or `nil` for no limit"
  @type limit() :: {pos_integer(), pos_integer()} | nil

  @doc """
  Return the mode to use instead of the display's own choice, or `nil` to keep that.

  `modes` are the names from the kernel, with the display's own choice first. Modes with
  the same shape are preferred, so that the picture isn't stretched. Interlaced modes are
  ignored. The limit also applies to displays that are turned on their side.

  ## Examples

      iex> alias KioskDemo.Resolution
      iex> Resolution.choose(["3840x2160", "1920x1200", "1920x1080"], {1920, 1200})
      "1920x1080"
      iex> Resolution.choose(["1280x1024", "1024x768"], {1920, 1200})
      nil
      iex> Resolution.choose(["3840x2160", "1920x1080"], nil)
      nil
  """
  @spec choose([String.t()], limit()) :: String.t() | nil
  def choose([own | _] = modes, {_width, _height} = limit) do
    with {_, _} = own_size <- size(own),
         false <- fits?(own_size, limit) do
      modes
      |> Enum.filter(&fits?(size(&1), limit))
      |> Enum.max_by(&rank(size(&1), own_size), fn -> nil end)
    else
      _unknown_or_fits -> nil
    end
  end

  def choose(_modes, _limit), do: nil

  defp size(mode) do
    case Regex.run(~r/^(\d+)x(\d+)$/, mode, capture: :all_but_first) do
      [width, height] -> {String.to_integer(width), String.to_integer(height)}
      nil -> nil
    end
  end

  defp fits?(nil, _limit), do: false

  defp fits?({width, height}, {max_width, max_height}) do
    max(width, height) <= max(max_width, max_height) and
      min(width, height) <= min(max_width, max_height)
  end

  defp rank({width, height}, {own_width, own_height}) do
    same_shape? = width * own_height == height * own_width
    {same_shape?, width * height}
  end
end
