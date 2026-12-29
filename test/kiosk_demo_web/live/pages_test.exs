defmodule KioskDemoWeb.PagesTest do
  use KioskDemoWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  test "the home page links to the demos and shows the firmware", %{conn: conn} do
    {:ok, view, html} = live(conn, ~p"/")
    assert has_element?(view, ~s(a[href="/gpio"]))
    assert html =~ "0.0.0"
  end

  test "the home page keeps its IP addresses up to date", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")
    send(view.pid, :refresh_ip_addresses)
    assert render(view) =~ "IP Addresses"
  end

  test "the GPIO page lists the simulated GPIOs", %{conn: conn} do
    {:ok, _view, html} = live(conn, ~p"/gpio")
    assert html =~ "Available GPIOs"
    assert html =~ "pair_0_0"
  end
end
