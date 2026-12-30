defmodule KioskDemoWeb.Plugs.DevPages do
  @moduledoc """
  Hides the developer pages if `KioskDemo.Settings.dev_pages?/0` says so.

  LiveDashboard can stop processes, and the GPIO page controls hardware. If they're turned off,
  they return 404, on the kiosk's own screen as well as over the network.
  """
  @behaviour Plug

  import Plug.Conn

  alias KioskDemo.Settings

  @impl Plug
  def init(opts), do: opts

  @impl Plug
  def call(conn, _opts) do
    if Settings.dev_pages?(), do: conn, else: conn |> send_resp(404, "Not Found") |> halt()
  end
end
