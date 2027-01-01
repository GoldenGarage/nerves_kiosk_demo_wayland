defmodule KioskDemo.QEMUMyelinTest do
  @moduledoc """
  Checks in a virtual machine which pages get the messages of Myelin's scripts. See
  `KioskDemo.QEMUTest` for how to run it. Its files are in `_build/qemu_myelin_test`.
  """
  use ExUnit.Case, async: false

  alias KioskDemo.QEMU
  alias KioskDemo.QEMU.Screen

  @moduletag :qemu
  @moduletag timeout: 180_000

  test "only trusted pages get messages from the screensaver" do
    dir = Path.expand("_build/qemu_myelin_test")
    File.rm_rf!(dir)
    File.mkdir_p!(dir)
    vm = QEMU.start!(dir)
    on_exit(fn -> QEMU.stop(vm) end)

    assert messages(vm, "http://localhost:4000") =~ ~s(messages: ["myelin:screensaver:show"])
    assert messages(vm, "http://localhost:1") =~ "messages: []"

    # It still works there. Its background is black, and the home page is light.
    dark = fn <<blue, green, red, _>> -> blue + green + red < 60 end
    %Screen{pixels: pixels} = QEMU.screenshot!(vm, "screensaver")
    colors = for <<pixel::binary-4 <- pixels>>, do: pixel
    assert Enum.count(colors, dark) / length(colors) > 0.8
  end

  # Starts the browser again with one trusted address, and waits for the screensaver. Returns what
  # the home page got. Its address is http://localhost:4000.
  defp messages(vm, trusted) do
    QEMU.run_code!(vm, """
    Application.put_env(:myelin, :trusted_origins, ["#{trusted}"])
    Application.put_env(:myelin, :scripts, %{"screensaver" => %{enabled: true, idle: 3}})
    :ok = Supervisor.terminate_child(KioskDemo.Supervisor, KioskDemo.KioskSupervisor)
    :erlang.trace_pattern({KioskDemoWeb.HomeLive, :handle_event, 3}, true, [])
    :erlang.trace_pattern({KioskDemoWeb.HomeLive, :mount, 3}, true, [])
    :erlang.trace(:all, true, [:call])
    {:ok, _pid} = Supervisor.restart_child(KioskDemo.Supervisor, KioskDemo.KioskSupervisor)

    # The page is opened twice, without and with a connection
    for _ <- 1..2, do: (receive do {:trace, _, :call, {_, :mount, _}} -> :ok after 20_000 -> raise "no page" end)
    Process.sleep(8_000)
    {:messages, all} = Process.info(self(), :messages)
    IO.inspect(for({:trace, _, :call, {_, :handle_event, [name | _]}} <- all, do: name), label: "messages")
    """)
  end
end
