defmodule KioskDemo.LogFilter do
  @moduledoc """
  Drops two kernel messages that would push everything else out of `RingLogger`.

  The display hardware of a Raspberry Pi 4 can only read the first gigabyte of memory. If a
  picture is somewhere else, the kernel tries to copy it, which fails because pictures are
  larger than the 256 KiB that it can copy in one piece. It logs "swiotlb buffer is full", and
  the picture is drawn another way. This can happen for every picture. The kernel also logs how
  many of these messages it left out, as "swiotlb_tbl_map_single: 591 callbacks suppressed".

  Animations still ran at 59 frames per second while a Raspberry Pi 400 logged this.

  If the picture ever flickers or stops, look at these messages. With Linux 6.18.65, a copy can
  succeed by chance, and then the display shows an old picture. See
  <https://github.com/raspberrypi/linux/issues/7816>. `uninstall/0` shows the messages again.

  Only messages from the kernel log are considered. An application message that mentions swiotlb
  is kept.

  ## Writing your own filter

  Erlang permanently removes a filter that raises. Match only what you know how
  to handle and end with a catch-all clause that returns `:ignore`. Use a named
  function like `drop_swiotlb/2`, since anonymous functions stop working after
  a hot code upgrade.
  """

  @filter_id :kiosk_demo_drop_swiotlb

  @harmless ~r/swiotlb buffer is full|^swiotlb_tbl_map_single: \d+ callbacks suppressed/

  @doc """
  Install the filter. Calling this again has no effect.
  """
  @spec install() :: :ok
  def install() do
    case :logger.add_primary_filter(@filter_id, {&__MODULE__.drop_swiotlb/2, []}) do
      :ok -> :ok
      {:error, {:already_exist, @filter_id}} -> :ok
    end
  end

  @doc """
  Remove the filter to see every kernel message again.
  """
  @spec uninstall() :: :ok
  def uninstall() do
    _ = :logger.remove_primary_filter(@filter_id)
    :ok
  end

  @doc """
  The `:logger` filter function.

  ## Examples

      iex> kernel = %{application: :"$kmsg"}
      iex> message = "vc4-drm gpu: swiotlb buffer is full (sz: 3145728 bytes)"
      iex> KioskDemo.LogFilter.drop_swiotlb(%{msg: {:string, message}, meta: kernel}, [])
      :stop
      iex> KioskDemo.LogFilter.drop_swiotlb(%{msg: {:string, message}, meta: %{}}, [])
      :ignore
  """
  @spec drop_swiotlb(:logger.log_event() | map(), term()) :: :stop | :ignore
  def drop_swiotlb(%{msg: {:string, message}, meta: %{application: :"$kmsg"}}, _extra)
      when is_binary(message) do
    if Regex.match?(@harmless, message), do: :stop, else: :ignore
  end

  def drop_swiotlb(_event, _extra), do: :ignore
end
