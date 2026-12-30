defmodule KioskDemo do
  @moduledoc """
  Kiosk demo top-level helpers.
  """

  alias KioskDemo.Cog
  alias KioskDemo.Settings

  @doc """
  Go to the kiosk's page, which is `NERVES_KIOSK_URL` or this application's home page
  """
  @spec home() :: :ok | {:error, term()}
  def home() do
    change_url(Settings.url())
  end

  @doc """
  Go to the gpio page
  """
  @spec gpio() :: :ok | {:error, term()}
  def gpio() do
    change_url("http://localhost:4000/gpio")
  end

  @doc """
  Go to the Phoenix LiveDashboard
  """
  @spec live_dashboard() :: :ok | {:error, term()}
  def live_dashboard() do
    change_url("http://localhost:4000/dev/dashboard/home/")
  end

  @doc """
  Go to the Nerves home page
  """
  @spec nerves_project_org() :: :ok | {:error, term()}
  def nerves_project_org() do
    change_url("https://nerves-project.org/")
  end

  @doc """
  Go to the Phoenix Framework home page
  """
  @spec phoenixframework_org() :: :ok | {:error, term()}
  def phoenixframework_org() do
    change_url("https://www.phoenixframework.org/")
  end

  @doc """
  Show a jellyfish animation
  """
  @spec jellyfish() :: :ok | {:error, term()}
  def jellyfish() do
    change_url("https://akirodic.com/p/jellyfish/")
  end

  @doc """
  Change to the specified URL, showing a loading spinner during the transition.
  """
  @spec change_url(String.t()) :: :ok | {:error, term()}
  def change_url(url) when is_binary(url) do
    url |> loading_url() |> Cog.open_url()
  end

  @doc """
  Return the address that the browser opens first.

  It's always the loading page, which then opens the kiosk's page. There are two reasons:

    * WebKit starts with a size of 1024x768. On a larger display, the lower right corner of the
      first page can stay black until something there changes.
    * It waits for the network if the kiosk's page is a website.
  """
  @spec start_url() :: String.t()
  def start_url(), do: loading_url(Settings.url())

  defp loading_url(url) do
    KioskDemoWeb.Endpoint.url() <> "/loading?" <> URI.encode_query(next: url)
  end

  @doc false
  @spec ssh_show_prompt(:ssh.ip_port(), charlist(), charlist()) ::
          {charlist(), charlist(), charlist(), boolean()}
  def ssh_show_prompt(_peer, _username, _service) do
    {:ok, name} = :inet.gethostname()

    hint = if Settings.public_password?(), do: ~s( # Use password "kiosk")

    msg = """
    https://github.com/nerves-web-kiosk/kiosk_demo

    ssh kiosk@#{name}.local#{hint}
    """

    {~c"Nerves Web Kiosk Example", to_charlist(msg), ~c"Password: ", false}
  end
end
