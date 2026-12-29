defmodule KioskDemoWeb.Plugs.ContentSecurityPolicyTest do
  use KioskDemoWeb.ConnCase, async: true

  @paths [
    "/",
    "/loading?next=http://localhost:4000/",
    "/dashboard",
    "/dev/dashboard/home",
    "/gpio"
  ]

  defp nonce(conn) do
    [policy] = get_resp_header(conn, "content-security-policy")
    [_all, nonce] = Regex.run(~r/script-src 'self' 'nonce-([^']+)'(?:;|$)/, policy)
    nonce
  end

  for path <- @paths do
    test "#{path} only has scripts that the policy allows", %{conn: conn} do
      conn = get(conn, unquote(path))
      document = conn |> html_response(200) |> LazyHTML.from_document()

      inline = LazyHTML.query(document, "script:not([src])")
      assert Enum.all?(LazyHTML.attribute(inline, "nonce"), &(&1 == nonce(conn)))
      assert Enum.count(LazyHTML.attribute(inline, "nonce")) == Enum.count(inline)

      for source <- LazyHTML.attribute(LazyHTML.query(document, "script[src]"), "src") do
        assert String.starts_with?(source, "/")
      end

      assert Enum.empty?(LazyHTML.query(document, "[onclick], [onload], [onerror]"))
    end
  end

  test "every response has a new nonce", %{conn: conn} do
    refute nonce(get(conn, "/")) == nonce(get(conn, "/"))
  end
end
