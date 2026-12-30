defmodule KioskDemo.Reachability do
  @moduledoc """
  Finds out whether a website can be opened yet.

  A device needs some seconds after power-on to join the network and to set its clock. If the
  browser opened an outside page before that, it would show an error and stay there.
  """

  @connect_timeout 2_000

  @doc """
  Check that the website's server accepts connections.

  For `https`, the clock has to be right too, because certificates are only valid for some
  time. That's not required any more when the device has been running for a minute.
  """
  @spec ready?(String.t()) :: boolean()
  def ready?(url), do: url |> URI.parse() |> check()

  # NervesTime is only available on devices
  if Mix.target() == :host do
    defp check(uri), do: accepts_connections?(uri)
  else
    # A network can block time servers. The clock may be good enough even then.
    @clock_timeout 60_000

    defp check(uri), do: clock_ready?(uri.scheme) and accepts_connections?(uri)

    defp clock_ready?("https"), do: NervesTime.synchronized?() or uptime() > @clock_timeout
    defp clock_ready?(_scheme), do: true

    defp uptime(), do: :wall_clock |> :erlang.statistics() |> elem(0)
  end

  defp accepts_connections?(uri) do
    Enum.any?([:inet, :inet6], fn family ->
      host = String.to_charlist(uri.host)

      case :gen_tcp.connect(host, uri.port, [family], @connect_timeout) do
        {:ok, socket} -> :gen_tcp.close(socket) == :ok
        {:error, _reason} -> false
      end
    end)
  end
end
