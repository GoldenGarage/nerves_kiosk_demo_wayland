defmodule KioskDemo.QEMUTimezoneTest do
  @moduledoc """
  Checks in a virtual machine that web pages have the time of `NERVES_KIOSK_TIMEZONE`. See
  `KioskDemo.QEMUTest` for how to run it. Its files are in `_build/qemu_timezone_test`.
  """
  use ExUnit.Case, async: false

  alias KioskDemo.QEMU

  @moduletag :qemu
  @moduletag timeout: 180_000

  # Minutes behind UTC, in winter and in summer
  @page """
  <!doctype html><script>
  const name = Intl.DateTimeFormat().resolvedOptions().timeZone
  const minutes = month => new Date(2026, month, 1).getTimezoneOffset()
  fetch("/result?" + [name, minutes(0), minutes(6)])
  </script>
  """

  test "a web page has the chosen timezone" do
    dir = Path.expand("_build/qemu_timezone_test")
    File.rm_rf!(dir)
    File.mkdir_p!(dir)
    {:ok, server} = :gen_tcp.listen(0, [:binary, active: false, reuseaddr: true])
    {:ok, port} = :inet.port(server)

    settings = [
      {"NERVES_KIOSK_URL", "http://10.0.2.2:#{port}/"},
      {"NERVES_KIOSK_TIMEZONE", "America/Los_Angeles"}
    ]

    vm = QEMU.start!(dir, settings)
    on_exit(fn -> QEMU.stop(vm) end)

    assert result(server) == "America/Los_Angeles,480,420"
  end

  # The device first connects without a request, to find out if the website is there
  defp result(server) do
    {:ok, socket} = :gen_tcp.accept(server, 60_000)
    request = :gen_tcp.recv(socket, 0, 5_000)
    head = "HTTP/1.1 200 OK\r\ncontent-type: text/html\r\ncontent-length: #{byte_size(@page)}"
    _ = :gen_tcp.send(socket, [head, "\r\nconnection: close\r\n\r\n", @page])
    :gen_tcp.close(socket)

    with {:ok, request} <- request,
         [_line, result] <- Regex.run(~r{^GET /result\?(\S*) }, request) do
      URI.decode(result)
    else
      _other -> result(server)
    end
  end
end
