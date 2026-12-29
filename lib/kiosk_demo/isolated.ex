defmodule KioskDemo.Isolated do
  @moduledoc """
  Runs a function in a process of its own, so that it can't stop the caller.

  Some libraries link themselves to the processes that use them. If the library's
  process stops later, so do those processes, even when they've long been doing
  something else. `KioskDemo.Cog` uses this for the `:dbus` library.
  """

  @doc """
  Run `fun` and return its result, or an error if it raised or exited.

  Waits for as long as `fun` takes.

  ## Examples

      iex> KioskDemo.Isolated.run(fn -> :done end)
      :done
      iex> KioskDemo.Isolated.run(fn -> exit(:disconnected) end)
      {:error, :disconnected}
  """
  @spec run((-> result)) :: result | {:error, term()} when result: term()
  def run(fun) when is_function(fun, 0) do
    caller = self()
    reply = make_ref()
    {_pid, monitor} = spawn_monitor(fn -> send(caller, {reply, fun.()}) end)

    receive do
      {^reply, result} ->
        Process.demonitor(monitor, [:flush])
        result

      {:DOWN, ^monitor, :process, _pid, reason} ->
        {:error, reason}
    end
  end
end
