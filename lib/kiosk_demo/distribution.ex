defmodule KioskDemo.Distribution do
  @moduledoc """
  Erlang distribution, for `mix upload.hotswap` and for debugging from another computer.

  Another node with the right cookie can run any code as root. `KioskDemo.Settings.distribution?/0`
  says whether to allow that.

  Each device creates its own cookie. Read it over SSH:

      KioskDemo.Distribution.cookie()

  and use it on your computer:

      KIOSK_DEMO_COOKIE="..." mix upload.hotswap
  """

  require Logger

  @node_name :"kiosk_demo@nerves.local"

  @doc """
  Return the child specs to supervise: none if distribution is turned off.

  ## Examples

      iex> KioskDemo.Distribution.child_specs(false)
      []
      iex> [{Task, _start}] = KioskDemo.Distribution.child_specs(true)
  """
  @spec child_specs(boolean()) :: [Supervisor.module_spec()]
  def child_specs(enabled? \\ KioskDemo.Settings.distribution?()) do
    if enabled?, do: [{Task, &start/0}], else: []
  end

  @doc """
  Return this device's cookie, creating it on first use.
  """
  @spec cookie() :: atom()
  # The only input is a file that this device wrote, so this makes one atom
  # credo:disable-for-next-line Credo.Check.Warning.UnsafeToAtom
  def cookie(), do: "cookie" |> KioskDemo.Secret.fetch() |> String.to_atom()

  defp start() do
    with {_output, 0} <- System.cmd("epmd", ["-daemon"]),
         {:ok, _pid} <- Node.start(@node_name) do
      true = Node.set_cookie(cookie())
      advertise()
      Logger.warning("Other Erlang nodes can connect to #{@node_name}")
    else
      error -> Logger.error("Could not start Erlang distribution: #{inspect(error)}")
    end
  end

  if Mix.target() == :host do
    defp advertise(), do: :ok
  else
    defp advertise() do
      MdnsLite.add_mdns_service(%{id: :epmd, protocol: "epmd", transport: "tcp", port: 4369})
    end
  end
end
