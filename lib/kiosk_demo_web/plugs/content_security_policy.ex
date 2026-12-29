defmodule KioskDemoWeb.Plugs.ContentSecurityPolicy do
  @moduledoc """
  Tells the browser to only run scripts and load files that come from this application.

  If someone manages to add a script to a page, for example through the name of a WiFi network, the
  browser refuses to run it.

  A script that's written directly in a template needs this response's nonce:

      <script nonce={@csp_nonce}>

  Attributes such as `onclick` never work. Use `Phoenix.LiveView.JS` or a hook instead. To
  load something from another website, add it to the directive that the browser's console
  mentions.

  Styles in templates are allowed, because LiveDashboard and Myelin's on-screen tools use
  them.
  """
  @behaviour Plug

  import Plug.Conn

  @impl Plug
  def init(opts), do: opts

  @impl Plug
  def call(conn, _opts) do
    nonce = 18 |> :crypto.strong_rand_bytes() |> Base.url_encode64()

    conn
    |> assign(:csp_nonce, nonce)
    |> put_resp_header("content-security-policy", policy(nonce))
  end

  defp policy(nonce) do
    Enum.join(
      [
        "default-src 'self'",
        "script-src 'self' 'nonce-#{nonce}'",
        "style-src 'self' 'unsafe-inline'",
        # The style sheets contain icons and a font
        "img-src 'self' data:",
        "font-src 'self' data:",
        "object-src 'none'",
        "base-uri 'self'",
        "form-action 'self'",
        "frame-ancestors 'self'"
      ],
      "; "
    )
  end
end
