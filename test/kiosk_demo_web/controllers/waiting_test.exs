defmodule KioskDemoWeb.WaitingTest do
  # Changes the kiosk's page for the whole application
  use KioskDemoWeb.ConnCase, async: false

  alias Nerves.Runtime.KV

  setup do
    {:ok, server} = :gen_tcp.listen(0, ip: {127, 0, 0, 1})
    {:ok, port} = :inet.port(server)
    url = "http://127.0.0.1:#{port}/menu?a=1&b=2"
    :ok = KV.put("kiosk_url", url)
    on_exit(fn -> KV.put("kiosk_url", "") end)
    {:ok, server: server, url: url}
  end

  defp loading(conn, url), do: conn |> get(~p"/loading?#{[next: url]}") |> html_response(200)

  test "waits for the kiosk's page, and then opens it", %{conn: conn, server: server, url: url} do
    html = loading(conn, url)
    assert html =~ "Loading…"
    assert html =~ "location.replace"
    refute html =~ "http-equiv"

    :ok = :gen_tcp.close(server)
    html = loading(conn, url)
    assert html =~ "Waiting for 127.0.0.1…"
    assert html =~ ~s(<meta http-equiv="refresh" content="2">)
    refute html =~ "location.replace"
  end

  test "doesn't tell whether other addresses can be reached", %{conn: conn, server: server} do
    :ok = :gen_tcp.close(server)
    assert loading(conn, "http://127.0.0.1:1/") =~ "location.replace"
  end

  test "the browser starts with the loading page", %{url: url} do
    assert %URI{path: "/loading", query: query} = URI.parse(KioskDemo.start_url())
    assert URI.decode_query(query) == %{"next" => url}

    :ok = KV.put("kiosk_url", "")
    assert %URI{path: "/loading", query: query} = URI.parse(KioskDemo.start_url())
    assert URI.decode_query(query) == %{"next" => "http://localhost:4000/"}
  end
end
