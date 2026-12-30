defmodule KioskDemoWeb.LoadingController do
  @moduledoc false
  use KioskDemoWeb, :controller

  alias KioskDemo.Reachability
  alias KioskDemo.Settings

  @safe_schemes ~w(http https)

  def show(conn, %{"next" => next}) when is_binary(next) do
    if safe?(next) do
      conn
      |> put_resp_content_type("text/html")
      |> send_resp(200, render_html(next, conn.assigns.csp_nonce, wait?(next)))
    else
      send_resp(conn, 400, "invalid `next` URL")
    end
  end

  def show(conn, _params), do: send_resp(conn, 400, "missing `next`")

  defp safe?(url) do
    case URI.new(url) do
      {:ok, %URI{scheme: s, host: h}} when s in @safe_schemes -> h not in [nil, ""]
      _ -> false
    end
  end

  # Only the kiosk's own page is checked. Otherwise, anyone who can open this page could use it
  # to find out which computers and ports the device can reach.
  defp wait?(next) do
    next == Settings.url() and next != Settings.default_url() and not Reachability.ready?(next)
  end

  # `next` comes from the outside. It's only used as an escaped attribute and never
  # becomes part of the script.
  defp render_html(next, nonce, wait?) do
    """
    <!doctype html>
    <html>
    <head>
      <meta charset="utf-8">
      <title>Loading…</title>
      #{if wait?, do: ~s(<meta http-equiv="refresh" content="2">)}
      <style>
        html, body { margin: 0; height: 100%; background: #111; color: #eee;
          font-family: system-ui, sans-serif; overflow: hidden; }
        body { display: flex; align-items: center; justify-content: center; }
        .label { font-size: 3rem; font-weight: 300; letter-spacing: 0.05em; }
      </style>
    </head>
    <body data-next="#{Plug.HTML.html_escape(next)}">
      <div class="label">#{label(next, wait?)}</div>
      #{if not wait?, do: forward_script(nonce)}
    </body>
    </html>
    """
  end

  defp label(_next, false), do: "Loading…"
  defp label(next, true), do: "Waiting for #{Plug.HTML.html_escape(URI.parse(next).host)}…"

  defp forward_script(nonce) do
    """
    <script nonce="#{nonce}">
      window.addEventListener('load', function() {
        requestAnimationFrame(function() {
          window.location.replace(document.body.dataset.next);
        });
      });
    </script>
    """
  end
end
