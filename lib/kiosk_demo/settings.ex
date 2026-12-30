defmodule KioskDemo.Settings do
  @moduledoc """
  Settings that are chosen when the MicroSD card is written.

  `mix burn` copies them from environment variables to the card, see
  `config/provisioning.conf`. They aren't part of the firmware file, and firmware updates
  don't change them.

  | Variable           | Meaning                                             |
  | ------------------ | --------------------------------------------------- |
  | `NERVES_KIOSK_URL` | The page to show, as an `http` or `https` address   |
  """

  alias Nerves.Runtime.KV

  require Logger

  @default_url "http://localhost:4000/"

  @doc """
  Return the address of this application's own home page.
  """
  @spec default_url() :: String.t()
  def default_url(), do: @default_url

  @doc """
  Return the address of the page that the kiosk shows.

  It's this application's home page if nothing was chosen, or if the address can't be used.

  ## Examples

      iex> KioskDemo.Settings.url(%{"kiosk_url" => "https://example.com/menu"})
      "https://example.com/menu"
      iex> KioskDemo.Settings.url(%{})
      "http://localhost:4000/"
  """
  @spec url(%{optional(String.t()) => String.t()}) :: String.t()
  def url(kv \\ KV.get_all()) do
    url = String.trim(kv["kiosk_url"] || "")

    cond do
      url == "" ->
        @default_url

      web_url?(url) ->
        url

      true ->
        Logger.error("NERVES_KIOSK_URL isn't an http or https address: #{inspect(url)}")
        @default_url
    end
  end

  defp web_url?(url) do
    case URI.new(url) do
      {:ok, %URI{scheme: scheme, host: host}} when scheme in ["http", "https"] ->
        host not in [nil, ""]

      _other ->
        false
    end
  end
end
