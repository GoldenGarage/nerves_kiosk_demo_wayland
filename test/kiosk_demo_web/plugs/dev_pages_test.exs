defmodule KioskDemoWeb.Plugs.DevPagesTest do
  # Changes a setting
  use KioskDemoWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Nerves.Runtime.KV

  @paths ["/gpio", "/dashboard", "/dev/dashboard", "/dev/dashboard/home"]

  setup do
    on_exit(fn -> KV.put("kiosk_dev_pages", "") end)
  end

  defp choose(value), do: :ok = KV.put("kiosk_dev_pages", value)

  test "the pages are available when they're turned on", %{conn: conn} do
    choose("true")
    for path <- @paths, do: assert(get(conn, path).status in [200, 302])

    {:ok, view, _html} = live(conn, ~p"/")
    for path <- ["/gpio", "/dashboard"], do: assert(has_element?(view, ~s(a[href="#{path}"])))
  end

  test "the pages and links don't exist when they're turned off", %{conn: conn} do
    choose("false")
    for path <- @paths, do: assert(conn |> get(path) |> response(404))

    {:ok, view, _html} = live(conn, ~p"/")
    for path <- ["/gpio", "/dashboard"], do: refute(has_element?(view, ~s(a[href="#{path}"])))
  end

  test "an open page can't move to them without a new request" do
    session = fn path ->
      Phoenix.Router.route_info(KioskDemoWeb.Router, "GET", path, "").phoenix_live_view
      |> elem(3)
      |> Map.fetch!(:name)
    end

    assert session.("/gpio") == session.("/dashboard")
    refute session.("/gpio") == session.("/")
  end
end
