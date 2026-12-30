defmodule KioskDemoWeb.ErrorHTMLTest do
  use KioskDemoWeb.ConnCase, async: true

  # Bring render_to_string/4 for testing custom views
  import Phoenix.Template

  for {template, message} <- [
        {"404", "This page doesn&#39;t exist."},
        {"500", "Something went wrong."},
        {"400", "Something went wrong."}
      ] do
    test "#{template} has a plain message and a link home" do
      html = render_to_string(KioskDemoWeb.ErrorHTML, unquote(template), "html", [])
      assert html =~ unquote(message)
      assert html =~ ~s(href="/")
    end
  end
end
