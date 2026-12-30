defmodule KioskDemo.KioskSupervisor do
  @moduledoc false
  use Supervisor

  alias KioskDemo.Settings

  @runtime_dir "/run"
  @poll_ms 500
  @max_retries 20
  @wayland_display "wayland-1"
  @drm_dir "/dev/dri"
  @drm_card_pattern ~r/^card[0-9]$/
  @dbus_socket_path "/run/dbus-session-bus"
  @dbus_session_bus_address "unix:path=#{@dbus_socket_path}"

  @spec start_link(keyword()) :: Supervisor.on_start()
  def start_link(args) do
    Supervisor.start_link(__MODULE__, args, name: __MODULE__)
  end

  @impl Supervisor
  def init(_args) do
    configure_dbus_session_bus()

    Settings.platform()
    |> child_specs(KioskDemo.start_url())
    |> Supervisor.init(strategy: :rest_for_one)
  end

  @doc """
  Return the programs in start order.

  With `:wayland`, Weston owns the display and the input devices, and Cog is its only client.
  With `:drm`, Cog owns the display. It ignores the mouse then.
  """
  @spec child_specs(Settings.platform(), String.t()) :: [Supervisor.child_spec()]
  def child_specs(:drm, url) do
    [
      dbus(),
      cog(["--platform=drm", "--platform-params=renderer=gles", url], [], &wait_for_card/0)
    ]
  end

  def child_specs(:wayland, url) do
    wait_for_weston = fn -> wait_for_path(Path.join(@runtime_dir, @wayland_display)) end

    [
      weston(),
      dbus(),
      cog(["--platform=wl", url], [{"WAYLAND_DISPLAY", @wayland_display}], wait_for_weston)
    ]
  end

  defp weston() do
    args = ["--shell=kiosk-shell.so", "--socket=#{@wayland_display}", "--continue-without-input"]

    daemon(:weston, "weston", args,
      env: [{"XDG_RUNTIME_DIR", @runtime_dir}],
      wait_for: &wait_for_card/0
    )
  end

  defp dbus() do
    args = ["--session", "--address=#{@dbus_session_bus_address}", "--nofork", "--syslog-only"]
    daemon(:dbus, "dbus-daemon", args, [])
  end

  defp cog(args, env, wait_for_display) do
    env =
      [
        {"XDG_RUNTIME_DIR", @runtime_dir},
        {"DBUS_SESSION_BUS_ADDRESS", @dbus_session_bus_address}
      ] ++ env ++ browser_fix() ++ Myelin.browser_env()

    daemon(:cog, "cog", args ++ Myelin.browser_args(),
      env: env,
      wait_for: fn ->
        wait_for_path(@dbus_socket_path)
        wait_for_display.()
      end
    )
  end

  # Without this, no page opens any more after the browser has shown another website.
  # See c_src/wpe_dmabuf_fix.c.
  if Mix.target() == :host do
    defp browser_fix(), do: []
  else
    @browser_fix "priv/native/#{Mix.target()}/wpe_dmabuf_fix.so"
    defp browser_fix(), do: [{"LD_PRELOAD", Application.app_dir(:kiosk_demo, @browser_fix)}]
  end

  defp daemon(id, command, args, opts) do
    opts = [stderr_to_stdout: true, log_output: :info, log_prefix: "#{id}: "] ++ opts
    Supervisor.child_spec({MuonTrap.Daemon, [command, args, opts]}, id: id)
  end

  defp wait_for_card(), do: wait_for_match(@drm_dir, @drm_card_pattern)

  # The :dbus library defaults the EXTERNAL SASL "cookie" to UID 1000; on Nerves
  # we run as root (UID 0). Also point the BEAM at the socket dbus-daemon is
  # about to serve on so :dbus clients reach the same bus as cog.
  defp configure_dbus_session_bus() do
    System.put_env("DBUS_SESSION_BUS_ADDRESS", @dbus_session_bus_address)
    Application.put_env(:dbus, :external_cookie, external_auth_cookie())
  end

  defp external_auth_cookie() do
    uid()
    |> Integer.to_string()
    |> Base.encode16(case: :lower)
  end

  defp uid() do
    with {:ok, content} <- File.read("/proc/self/status"),
         [_, uid] <- Regex.run(~r/^Uid:\s+(\d+)/m, content) do
      String.to_integer(uid)
    else
      _ -> 0
    end
  end

  defp wait_for_path(path, retries \\ @max_retries)

  defp wait_for_path(path, 0),
    do: raise(RuntimeError, "#{path} did not appear in time")

  defp wait_for_path(path, retries) do
    if File.exists?(path) do
      :ok
    else
      Process.sleep(@poll_ms)
      wait_for_path(path, retries - 1)
    end
  end

  defp wait_for_match(dir, regex, retries \\ @max_retries)

  defp wait_for_match(dir, regex, 0),
    do: raise(RuntimeError, "no entry matching #{inspect(regex)} appeared in #{dir}")

  defp wait_for_match(dir, regex, retries) do
    case File.ls(dir) do
      {:ok, files} ->
        if Enum.any?(files, &Regex.match?(regex, &1)) do
          :ok
        else
          Process.sleep(@poll_ms)
          wait_for_match(dir, regex, retries - 1)
        end

      {:error, _} ->
        Process.sleep(@poll_ms)
        wait_for_match(dir, regex, retries - 1)
    end
  end
end
