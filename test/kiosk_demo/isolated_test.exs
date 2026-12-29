defmodule KioskDemo.IsolatedTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog

  alias KioskDemo.Isolated

  doctest Isolated

  # Links itself to its callers, like the :dbus library does
  defmodule Clingy do
    use GenServer

    @impl GenServer
    def init(_arg), do: {:ok, nil}

    @impl GenServer
    def handle_call(:use, {pid, _tag}, state) do
      Process.link(pid)
      {:reply, :ok, state}
    end
  end

  # Calls Clingy, and keeps running until it's told to stop
  defp start_caller(clingy, call) do
    test = self()

    {pid, monitor} =
      spawn_monitor(fn ->
        send(test, {:called, call.(fn -> GenServer.call(clingy, :use) end)})
        receive do: ({:stop, reason} -> exit(reason))
      end)

    assert_receive {:called, :ok}
    {pid, monitor}
  end

  setup do
    {:ok, clingy} = GenServer.start(Clingy, nil)
    on_exit(fn -> Process.exit(clingy, :kill) end)
    {:ok, clingy: clingy}
  end

  test "the caller survives what it used", %{clingy: clingy} do
    {_pid, direct} = start_caller(clingy, & &1.())
    {_pid, isolated} = start_caller(clingy, &Isolated.run/1)

    Process.exit(clingy, :disconnected)
    assert_receive {:DOWN, ^direct, :process, _pid, :disconnected}
    refute_receive {:DOWN, ^isolated, :process, _pid, _reason}, 50
  end

  test "what the caller used survives the caller", %{clingy: clingy} do
    {pid, monitor} = start_caller(clingy, &Isolated.run/1)
    send(pid, {:stop, :crashed})
    assert_receive {:DOWN, ^monitor, :process, _pid, :crashed}
    assert GenServer.call(clingy, :use) == :ok
    Process.unlink(clingy)
  end

  test "returns an error if the function raises" do
    capture_log(fn ->
      assert {:error, {%RuntimeError{message: "oops"}, _stack}} =
               Isolated.run(fn -> raise "oops" end)
    end)
  end

  test "leaves no messages behind" do
    assert Isolated.run(fn -> 1 end) == 1
    assert Isolated.run(fn -> exit(:normal) end) == {:error, :normal}
    refute_receive _anything, 20
  end
end
