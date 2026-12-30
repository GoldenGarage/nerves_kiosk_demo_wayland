defmodule KioskDemoWeb.PasswordHintTest do
  # Changes a setting
  use KioskDemoWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Nerves.Runtime.KV

  defp prompt() do
    {_name, message, _prompt, _echo} = KioskDemo.ssh_show_prompt({{127, 0, 0, 1}, 1}, ~c"", ~c"")
    to_string(message)
  end

  test "tells the public password", %{conn: conn} do
    assert {:ok, _view, html} = live(conn, ~p"/")
    assert html =~ "Default password"
    assert prompt() =~ ~s(Use password "kiosk")
  end

  test "doesn't mention a password that was chosen", %{conn: conn} do
    :ok = KV.put("kiosk_password", "correct horse")
    on_exit(fn -> KV.put("kiosk_password", "") end)

    assert {:ok, _view, html} = live(conn, ~p"/")
    refute html =~ "Default password"
    refute html =~ "correct horse"
    refute prompt() =~ "password"
    refute prompt() =~ "correct horse"
  end
end
