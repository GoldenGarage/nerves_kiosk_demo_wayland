defmodule KioskDemoWeb.ErrorHTML do
  @moduledoc """
  This module is invoked by your endpoint in case of errors on HTML requests.

  See config/config.exs.
  """
  use KioskDemoWeb, :html

  # A kiosk has no back button, so there's a link to the home page
  @spec render(String.t(), map()) :: Phoenix.LiveView.Rendered.t()
  def render(template, _assigns) do
    assigns = %{message: message(template)}

    ~H"""
    <!DOCTYPE html>
    <html lang="en">
      <head>
        <meta charset="utf-8" />
        <title>{@message}</title>
        <link rel="stylesheet" href="/assets/css/app.css" />
      </head>
      <body class="h-screen flex flex-col items-center justify-center gap-8">
        <h1 class="text-3xl font-semibold">{@message}</h1>
        <a href="/" class="btn btn-primary btn-lg">Home</a>
      </body>
    </html>
    """
  end

  defp message("404" <> _format), do: "This page doesn't exist."
  defp message(_template), do: "Something went wrong."
end
