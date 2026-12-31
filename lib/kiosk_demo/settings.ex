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
  | `NERVES_KIOSK_SSH_KEY`  | The public key for SSH. Without a password, only it works. |
  | `NERVES_KIOSK_PASSWORD` | The password for SSH. It's `kiosk` if nothing was chosen.  |
  | `NERVES_KIOSK_DEV_PAGES` | `true` or `false`, for LiveDashboard and the GPIO page.   |
  | `NERVES_KIOSK_DISTRIBUTION` | `true` or `false`, for connections from Erlang nodes.  |
  | `NERVES_KIOSK_LAN_ACCESS` | `true` or `false`, for opening the pages from the network. |
  | `NERVES_KIOSK_TIMEZONE` | For the time on web pages, such as `America/Los_Angeles`.  |
  |                         | `mix burn` sets the one of the computer if it's missing.   |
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
  Check that every chosen SSH key is a public key. It's also true if there are none.

  ## Examples

      iex> KioskDemo.Settings.valid_ssh_keys?(%{"kiosk_ssh_key" => "id_ed25519.pub"})
      false
      iex> KioskDemo.Settings.valid_ssh_keys?(%{})
      true
  """
  @spec valid_ssh_keys?(%{optional(String.t()) => String.t()}) :: boolean()
  def valid_ssh_keys?(kv \\ KV.get_all()), do: kv |> ssh_key_lines() |> Enum.all?(&public_key?/1)

  defp ssh_key_lines(kv) do
    (kv["kiosk_ssh_key"] || "")
    |> String.split("\n")
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
  end

  defp public_key?(line) do
    match?([{_key, _attributes} | _], :ssh_file.decode(line, :auth_keys))
  rescue
    _error -> false
  end

  @doc """
  Check whether SSH has the public password, because no other one and no key was chosen.

  `config/runtime.exs` sets what was chosen.

  ## Examples

      iex> KioskDemo.Settings.public_password?(%{"kiosk_password" => "correct horse"})
      false
      iex> KioskDemo.Settings.public_password?(%{"kiosk_ssh_key" => "ssh-ed25519 AAAA"})
      false
      iex> KioskDemo.Settings.public_password?(%{})
      true
  """
  @spec public_password?(%{optional(String.t()) => String.t()}) :: boolean()
  def public_password?(kv \\ KV.get_all()) do
    (kv["kiosk_password"] || "") == "" and ssh_key_lines(kv) == []
  end

  @doc """
  Check whether LiveDashboard and the GPIO page are available.

  If nothing was chosen, it's the value of `config :kiosk_demo, dev_pages: true`. They aren't
  available if the setting can't be understood.

  ## Examples

      iex> KioskDemo.Settings.dev_pages?(%{"kiosk_dev_pages" => "true"})
      true
      iex> KioskDemo.Settings.dev_pages?(%{"kiosk_dev_pages" => "false"})
      false
  """
  @spec dev_pages?(%{optional(String.t()) => String.t()}) :: boolean()
  def dev_pages?(kv \\ KV.get_all()) do
    allowed?(kv["kiosk_dev_pages"], :dev_pages, "NERVES_KIOSK_DEV_PAGES")
  end

  @doc """
  Check whether other Erlang nodes can connect, which gives them full control.

  If nothing was chosen, it's the value of `config :kiosk_demo, distribution: true`. They can't
  connect if the setting can't be understood.

  ## Examples

      iex> KioskDemo.Settings.distribution?(%{"kiosk_distribution" => "true"})
      true
      iex> KioskDemo.Settings.distribution?(%{"kiosk_distribution" => "false"})
      false
  """
  @spec distribution?(%{optional(String.t()) => String.t()}) :: boolean()
  def distribution?(kv \\ KV.get_all()) do
    allowed?(kv["kiosk_distribution"], :distribution, "NERVES_KIOSK_DISTRIBUTION")
  end

  @doc """
  Check whether other devices on the network can open this application's pages.

  If nothing was chosen, it's the value of `config :kiosk_demo, lan_access: true`. They can't if
  the setting can't be understood.

  ## Examples

      iex> KioskDemo.Settings.lan_access?(%{"kiosk_lan_access" => "true"})
      true
      iex> KioskDemo.Settings.lan_access?(%{"kiosk_lan_access" => "false"})
      false
  """
  @spec lan_access?(%{optional(String.t()) => String.t()}) :: boolean()
  def lan_access?(kv \\ KV.get_all()) do
    allowed?(kv["kiosk_lan_access"], :lan_access, "NERVES_KIOSK_LAN_ACCESS")
  end

  @doc """
  Return the name of the timezone for web pages, or `nil` for UTC.

  ## Examples

      iex> KioskDemo.Settings.timezone(%{"kiosk_timezone" => "America/Los_Angeles"})
      "America/Los_Angeles"
      iex> KioskDemo.Settings.timezone(%{})
      nil
  """
  @spec timezone(%{optional(String.t()) => String.t()}) :: String.t() | nil
  def timezone(kv \\ KV.get_all()) do
    name = String.trim(kv["kiosk_timezone"] || "")

    cond do
      name == "" ->
        nil

      timezone_name?(name) ->
        name

      true ->
        Logger.error("NERVES_KIOSK_TIMEZONE isn't the name of a timezone: #{inspect(name)}")
        nil
    end
  end

  @doc """
  Check that a text looks like the name of a timezone. It doesn't check that the timezone exists.
  """
  @spec timezone_name?(String.t()) :: boolean()
  def timezone_name?(name), do: name =~ ~r/\A[A-Za-z][A-Za-z0-9_+-]*(\/[A-Za-z0-9_+-]+)*\z/

  defp allowed?(value, default_key, variable) do
    case String.trim(value || "") do
      "" ->
        Application.get_env(:kiosk_demo, default_key, true)

      "true" ->
        true

      "false" ->
        false

      other ->
        Logger.error("#{variable} isn't true or false: #{inspect(other)}")
        false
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
