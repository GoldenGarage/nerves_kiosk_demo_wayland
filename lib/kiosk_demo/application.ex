defmodule KioskDemo.Application do
  # See https://elixir.hexdocs.pm/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl Application
  def start(_type, _args) do
    setup_wifi()
    warn_about_password()
    limit_web_server()

    children =
      [
        # Children for all targets
        # Starts a worker by calling: KioskDemo.Worker.start_link(arg)
        # {KioskDemo.Worker, arg},
      ] ++ phoenix_children() ++ children()

    # See https://elixir.hexdocs.pm/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: KioskDemo.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # List all child processes to be supervised
  if Mix.target() == :host do
    defp children() do
      [
        # Children that only run on the host
        # Starts a worker by calling: KioskDemo.Worker.start_link(arg)
        # {KioskDemo.Worker, arg},
      ]
    end
  else
    # Erlang's own list is empty until Erlang looks up a name
    defp nameservers() do
      for %{address: address} <- VintageNet.get(["name_servers"], []), do: {address, 53}
    end

    defp children() do
      :ok = KioskDemo.LogFilter.install()

      # NOTE: work around to stop watchers on targets
      Application.get_env(:kiosk_demo, KioskDemoWeb.Endpoint)
      |> Keyword.put(:watchers, [])
      |> then(&Application.put_env(:kiosk_demo, KioskDemoWeb.Endpoint, &1))

      [
        # Children for all targets except host
        KioskDemo.WiFiReconnector,
        # Starts a worker by calling: KioskDemo.Worker.start_link(arg)
        # {KioskDemo.Worker, arg},
        {KioskDemo.NameServer, local: &MdnsLite.query/1, nameservers: &nameservers/0},
        {KioskDemo.UdevdServer, []},
        {KioskDemo.KioskSupervisor, []}
      ] ++ KioskDemo.Distribution.child_specs()
    end
  end

  if Mix.target() == :host do
    defp warn_about_password(), do: :ok
  else
    defp warn_about_password() do
      require Logger

      if KioskDemo.Settings.public_password?() do
        Logger.warning(
          ~s(SSH has the public password "kiosk". Choose another with NERVES_KIOSK_PASSWORD, ) <>
            "or a key with NERVES_KIOSK_SSH_KEY."
        )
      end

      if not KioskDemo.Settings.valid_ssh_keys?() do
        Logger.error("NERVES_KIOSK_SSH_KEY isn't a public key, or one of its lines isn't")
      end
    end
  end

  defp phoenix_children() do
    [
      KioskDemoWeb.Telemetry,
      {DNSCluster, query: Application.get_env(:kiosk_demo, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: KioskDemo.PubSub},
      # Start a worker by calling: KioskDemo.Worker.start_link(arg)
      # {KioskDemo.Worker, arg},
      # Start to serve requests, typically the last entry
      {KioskDemoWeb.Endpoint, endpoint_options()}
    ]
  end

  # The dev and test configurations have a fixed key. Devices create their own. That can't be
  # done in runtime.exs, because it runs before Nerves has mounted the data partition.
  defp endpoint_options() do
    config = Application.get_env(:kiosk_demo, KioskDemoWeb.Endpoint, [])

    if config[:secret_key_base],
      do: [],
      else: [secret_key_base: KioskDemo.Secret.fetch("secret_key_base")]
  end

  # This changes the configuration, because it has priority over the options of the endpoint
  defp limit_web_server() do
    if not KioskDemo.Settings.lan_access?() do
      config = Application.get_env(:kiosk_demo, KioskDemoWeb.Endpoint, [])
      http = Keyword.put(config[:http] || [], :ip, {127, 0, 0, 1})
      Application.put_env(:kiosk_demo, KioskDemoWeb.Endpoint, Keyword.put(config, :http, http))
    end
  end

  if Mix.target() == :host do
    defp setup_wifi() do
      :ok
    end
  else
    defp setup_wifi() do
      alias Nerves.Runtime.KV

      kv = KV.get_all()

      if true?(kv["wifi_force"]) or not wlan0_configured?() do
        ssid = kv["wifi_ssid"]
        passphrase = kv["wifi_passphrase"]

        if not empty?(ssid) do
          _ = VintageNetWiFi.quick_configure(ssid, passphrase)
          :ok
        end
      end
    end

    defp wlan0_configured?() do
      VintageNet.get_configuration("wlan0") |> VintageNetWiFi.network_configured?()
    catch
      _, _ -> false
    end

    defp true?(""), do: false
    defp true?(nil), do: false
    defp true?("false"), do: false
    defp true?("FALSE"), do: false
    defp true?(_), do: true

    defp empty?(""), do: true
    defp empty?(nil), do: true
    defp empty?(_), do: false
  end
end
