defmodule KioskDemo.QEMUURLTest do
  @moduledoc """
  Checks in a virtual machine that the kiosk opens `NERVES_KIOSK_URL`. See `KioskDemo.QEMUTest`
  for how to run it. Its files are in `_build/qemu_url_test`.
  """
  use ExUnit.Case, async: false

  alias KioskDemo.QEMU
  alias KioskDemo.QEMU.Screen

  @moduletag :qemu
  @moduletag timeout: 180_000

  @path "/menu?a=1&b=%22"

  test "waits for the website, and opens it when it's there" do
    dir = Path.expand("_build/qemu_url_test")
    File.rm_rf!(dir)
    File.mkdir_p!(dir)

    # Reserve a port, but don't answer yet
    {:ok, server} = :gen_tcp.listen(0, [:binary, active: false, reuseaddr: true])
    {:ok, port} = :inet.port(server)
    :ok = :gen_tcp.close(server)

    # The other tests use Wayland
    settings = [
      {"NERVES_KIOSK_URL", "http://10.0.2.2:#{port}#{@path}"},
      {"NERVES_KIOSK_PLATFORM", "drm"}
    ]

    vm = QEMU.start!(dir, settings)
    on_exit(fn -> QEMU.stop(vm) end)

    waiting =
      QEMU.wait_until!(vm, "the loading page", fn ->
        screen = QEMU.screenshot!(vm, "waiting")
        Screen.color_count(screen) > 10 && screen
      end)

    {:ok, server} = :gen_tcp.listen(port, [:binary, active: false, reuseaddr: true])
    assert request(server) =~ "GET #{@path} HTTP/1.1"

    QEMU.wait_until!(vm, "the website", fn ->
      Screen.difference(waiting, QEMU.screenshot!(vm, "website")) > 0.9
    end)
  end

  # The device first connects without a request, to find out if the website is there
  defp request(server) do
    {:ok, socket} = :gen_tcp.accept(server, 30_000)

    case :gen_tcp.recv(socket, 0, 5_000) do
      {:ok, request} ->
        body = "<body style='background: green'><h1>The website</h1>"
        head = "HTTP/1.1 200 OK\r\ncontent-type: text/html\r\ncontent-length: #{byte_size(body)}"
        :ok = :gen_tcp.send(socket, [head, "\r\nconnection: close\r\n\r\n", body])
        :gen_tcp.close(socket)
        request

      {:error, :closed} ->
        request(server)
    end
  end
end
