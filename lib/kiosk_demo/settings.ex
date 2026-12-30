defmodule KioskDemo.Settings do
  @moduledoc """
  Settings that are chosen when the MicroSD card is written.

  `mix burn` copies them from environment variables to the card, see
  `config/provisioning.conf`. They aren't part of the firmware file, and firmware updates
  don't change them.

  | Variable                | Meaning                                                    |
  | ----------------------- | ---------------------------------------------------------- |
  | `NERVES_KIOSK_URL`      | The page to show, as an `http` or `https` address          |
  | `NERVES_KIOSK_PLATFORM` | `drm` draws directly to the display, which is fast.        |
  |                         | `wayland` uses a compositor, which is needed for a mouse.  |
  | `NERVES_KIOSK_PASSWORD` | The password for SSH. It's `kiosk` if nothing was chosen.  |
  """

  alias Nerves.Runtime.KV

  require Logger

  @default_url "http://localhost:4000/"
  @default_platform :wayland
  @platforms %{"drm" => :drm, "wayland" => :wayland}

  @typedoc "How the browser reaches the display"
  @type platform() :: :drm | :wayland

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

  @doc """
  Return how the browser reaches the display.

  ## Examples

      iex> KioskDemo.Settings.platform(%{"kiosk_platform" => "drm"})
      :drm
      iex> KioskDemo.Settings.platform(%{})
      :wayland
  """
  @spec platform(%{optional(String.t()) => String.t()}) :: platform()
  def platform(kv \\ KV.get_all()) do
    name = String.trim(kv["kiosk_platform"] || "")

    case @platforms do
      %{^name => platform} ->
        platform

      _unknown when name == "" ->
        @default_platform

      _unknown ->
        Logger.error("NERVES_KIOSK_PLATFORM isn't drm or wayland: #{inspect(name)}")
        @default_platform
    end
  end

  @doc """
  Check whether SSH has the public password, because no other one was chosen.

  `config/runtime.exs` sets the chosen one.

  ## Examples

      iex> KioskDemo.Settings.public_password?(%{"kiosk_password" => "correct horse"})
      false
      iex> KioskDemo.Settings.public_password?(%{})
      true
  """
  @spec public_password?(%{optional(String.t()) => String.t()}) :: boolean()
  def public_password?(kv \\ KV.get_all()), do: (kv["kiosk_password"] || "") == ""

  defp web_url?(url) do
    case URI.new(url) do
      {:ok, %URI{scheme: scheme, host: host}} when scheme in ["http", "https"] ->
        host not in [nil, ""]

      _other ->
        false
    end
  end
end
