defmodule KioskDemo.WestonLog do
  @moduledoc """
  Logs Weston's output without the messages about duplicate scroll events.

  Since version 1.19, libinput reports scrolling twice: with the event it always
  had, and with a new one for the kind of device. Weston 15 only handles the
  first. It logs `unknown libinput event 404` for the second, once for every step
  of a mouse wheel, which would push everything else out of `RingLogger`.

  Scrolling works, so these three are dropped:

    * 404 - `LIBINPUT_EVENT_POINTER_SCROLL_WHEEL`
    * 405 - `LIBINPUT_EVENT_POINTER_SCROLL_FINGER`
    * 406 - `LIBINPUT_EVENT_POINTER_SCROLL_CONTINUOUS`

  Other unknown events are still logged, since those could be input that's lost.
  """
  require Logger

  @duplicate_scroll ~r/unknown libinput event 40[456]\s*$/

  @doc """
  Log a line of Weston's output, unless it's about a duplicate scroll event.
  """
  @spec log(binary()) :: :ok
  def log(line) do
    if duplicate_scroll?(line) do
      :ok
    else
      Logger.info(["weston: ", String.replace_invalid(line)])
    end
  end

  @doc """
  Whether a line of Weston's output is about a duplicate scroll event.

  ## Examples

      iex> KioskDemo.WestonLog.duplicate_scroll?("[16:49:14.531] unknown libinput event 404")
      true
      iex> KioskDemo.WestonLog.duplicate_scroll?("[16:49:14.531] unknown libinput event 900")
      false
  """
  @spec duplicate_scroll?(binary()) :: boolean()
  def duplicate_scroll?(line), do: Regex.match?(@duplicate_scroll, line)
end
