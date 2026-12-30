defmodule KioskDemo.QEMU.Screen do
  @moduledoc """
  The screen of a virtual machine, seen through QEMU's VNC server.

  This is the small part of the
  [Remote Framebuffer Protocol](https://www.rfc-editor.org/rfc/rfc6143) that's needed to take
  a picture and to click.
  """

  @enforce_keys [:width, :height, :pixels]
  defstruct [:width, :height, :pixels]

  @typedoc "`pixels` has 4 bytes for each pixel, in the order blue, green, red, unused"
  @type t() :: %__MODULE__{width: pos_integer(), height: pos_integer(), pixels: binary()}

  @timeout 10_000

  # QEMU sends what it has right away, which can be from before the last change
  @settle_time 1_000

  @doc """
  Take a picture of the screen.
  """
  @spec capture!(Path.t()) :: t()
  def capture!(socket_path) do
    with_connection(socket_path, fn socket, width, height ->
      request_update(socket, width, height)
      _old = receive_update(socket, width, height)
      Process.sleep(@settle_time)
      request_update(socket, width, height)
      pixels = receive_update(socket, width, height)
      %__MODULE__{width: width, height: height, pixels: pixels}
    end)
  end

  @doc """
  Move the mouse and click with the left button.

  The mouse arrives in two steps, because Cog doesn't use the position where the pointer enters
  its window. It would click at the top left without another movement.
  """
  @spec click!(Path.t(), non_neg_integer(), non_neg_integer()) :: :ok
  def click!(socket_path, x, y) do
    with_connection(socket_path, fn socket, _width, _height ->
      for {buttons, distance} <- [{0, 10}, {0, 0}, {1, 0}, {0, 0}] do
        position = <<max(x - distance, 0)::16, max(y - distance, 0)::16>>
        :ok = :gen_tcp.send(socket, [<<5, buttons>>, position])
        Process.sleep(200)
      end

      :ok
    end)
  end

  @doc """
  Count the different colors. A blank screen has one.

  ## Examples

      iex> alias KioskDemo.QEMU.Screen
      iex> Screen.color_count(%Screen{width: 2, height: 1, pixels: <<1, 2, 3, 0, 1, 2, 3, 0>>})
      1
  """
  @spec color_count(t()) :: non_neg_integer()
  def color_count(%__MODULE__{pixels: pixels}) do
    for(<<color::24, _unused::8 <- pixels>>, uniq: true, do: color) |> length()
  end

  @doc """
  Return the part of the pixels that are different, from 0.0 to 1.0.

  ## Examples

      iex> alias KioskDemo.QEMU.Screen
      iex> a = %Screen{width: 2, height: 1, pixels: <<1, 2, 3, 0, 1, 2, 3, 0>>}
      iex> b = %Screen{width: 2, height: 1, pixels: <<1, 2, 3, 0, 9, 9, 9, 0>>}
      iex> Screen.difference(a, b)
      0.5
  """
  @spec difference(t(), t()) :: float()
  def difference(%__MODULE__{width: w, height: h} = a, %__MODULE__{width: w, height: h} = b) do
    count_different(a.pixels, b.pixels, 0) / (w * h)
  end

  defp count_different(<<a::32, rest_a::binary>>, <<b::32, rest_b::binary>>, count) do
    count_different(rest_a, rest_b, if(a == b, do: count, else: count + 1))
  end

  defp count_different(<<>>, <<>>, count), do: count

  @doc """
  Convert to a PNG file's contents.

  ## Examples

      iex> alias KioskDemo.QEMU.Screen
      iex> <<137, "PNG", _rest::binary>> =
      ...>   Screen.to_png(%Screen{width: 1, height: 1, pixels: <<0, 0, 255, 0>>})
  """
  @spec to_png(t()) :: binary()
  def to_png(%__MODULE__{width: width, height: height, pixels: pixels}) do
    rows =
      for <<row::binary-size(^width * 4) <- pixels>>, into: "" do
        colors = for <<b, g, r, _unused <- row>>, into: "", do: <<r, g, b>>
        <<0, colors::binary>>
      end

    <<137, "PNG\r\n", 26, "\n">> <>
      chunk("IHDR", <<width::32, height::32, 8, 2, 0, 0, 0>>) <>
      chunk("IDAT", :zlib.compress(rows)) <>
      chunk("IEND", "")
  end

  defp chunk(type, data) do
    <<byte_size(data)::32, type::binary, data::binary, :erlang.crc32([type, data])::32>>
  end

  defp with_connection(socket_path, fun) do
    {:ok, socket} = :gen_tcp.connect({:local, socket_path}, 0, [:binary, active: false], @timeout)

    try do
      {width, height} = handshake(socket)
      fun.(socket, width, height)
    after
      :gen_tcp.close(socket)
    end
  end

  # Version, security type 1 (none), and then a shared session
  defp handshake(socket) do
    "RFB " <> _version = read(socket, 12)
    :ok = :gen_tcp.send(socket, "RFB 003.008\n")
    <<count>> = read(socket, 1)
    true = 1 in :binary.bin_to_list(read(socket, count))
    :ok = :gen_tcp.send(socket, <<1>>)
    <<0::32>> = read(socket, 4)
    :ok = :gen_tcp.send(socket, <<1>>)
    <<width::16, height::16, _format::binary-16, name_size::32>> = read(socket, 24)
    _name = read(socket, name_size)

    # 32 bits for each pixel, little-endian, with red, green and blue at bits 16, 8 and 0
    format = <<32, 24, 0, 1, 255::16, 255::16, 255::16, 16, 8, 0, 0::24>>
    :ok = :gen_tcp.send(socket, [<<0, 0::24>>, format])
    # Only uncompressed rectangles
    :ok = :gen_tcp.send(socket, <<2, 0, 1::16, 0::32>>)
    {width, height}
  end

  defp request_update(socket, width, height) do
    :ok = :gen_tcp.send(socket, <<3, 0, 0::16, 0::16, width::16, height::16>>)
  end

  # Rectangles are collected as rows, until the whole screen has arrived
  defp receive_update(socket, width, height) do
    rows = receive_rows(socket, %{}, width * height)

    for y <- 0..(height - 1), into: "" do
      rows |> Map.fetch!(y) |> Enum.sort() |> Enum.map_join(&elem(&1, 1))
    end
  end

  defp receive_rows(_socket, rows, missing) when missing <= 0, do: rows

  defp receive_rows(socket, rows, missing) do
    <<0, _padding, count::16>> = read(socket, 4)

    {rows, missing} =
      Enum.reduce(1..count//1, {rows, missing}, fn _index, {rows, missing} ->
        <<x::16, y::16, w::16, h::16, 0::32>> = read(socket, 12)
        data = read(socket, w * h * 4)

        rows =
          for {row, index} <- Enum.with_index(split(data, w * 4)), reduce: rows do
            rows -> Map.update(rows, y + index, %{x => row}, &Map.put(&1, x, row))
          end

        {rows, missing - w * h}
      end)

    receive_rows(socket, rows, missing)
  end

  defp split(data, size), do: for(<<part::binary-size(^size) <- data>>, do: part)

  defp read(_socket, 0), do: ""

  defp read(socket, size) do
    {:ok, data} = :gen_tcp.recv(socket, size, @timeout)
    data
  end
end
