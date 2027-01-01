defmodule KioskDemo.KioskSupervisor do
  @moduledoc """
  Runs the programs that put web pages on the screen.

  The strategy is `:rest_for_one`, so if a program exits, the ones that depend on it are
  restarted too. They wait for a display before they start.

  When a program keeps failing, it's started again forever, about once a second. With the
  usual limit of 3 restarts in 5 seconds, the application would stop and the device would
  reboot. This way, SSH keeps working and you can find out what's wrong.
  """
  use Supervisor

  alias KioskDemo.Display
  alias KioskDemo.DisplayMonitor
  alias KioskDemo.MyelinScripts
  alias KioskDemo.Resolution
  alias KioskDemo.Settings
  alias KioskDemo.WestonConfig
  alias KioskDemo.WestonLog

  @runtime_dir "/run"
  @poll_ms 500

  # Three programs, at most one launch each per second
  @restart_delay 1_000
  @max_restarts 20
  @max_seconds 5

  @max_retries 20
  @wayland_display "wayland-1"
  # Displays with more pixels use a lower resolution, usually 1920x1080
  @max_resolution {1920, 1200}
  @weston_config Path.join(@runtime_dir, "weston.ini")
  @myelin_scripts Path.join(@runtime_dir, "myelin")
  @wayland_socket Path.join(@runtime_dir, @wayland_display)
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
    |> Supervisor.init(
      strategy: :rest_for_one,
      max_restarts: @max_restarts,
      max_seconds: @max_seconds
    )
  end

  @doc """
  Return the programs in start order.

  With `:wayland`, Weston owns the display and the input devices, and Cog is its only client.
  `KioskDemo.DisplayMonitor` comes first, because Weston has to restart for a different display.
  With `:drm`, Cog owns the display. It ignores the mouse then.
  """
  @spec child_specs(Settings.platform(), String.t()) :: [Supervisor.child_spec()]
  def child_specs(:drm, url) do
    [
      dbus(),
      cog(["--platform=drm", "--platform-params=renderer=gles", url], [], &Display.wait/0)
    ]
  end

  def child_specs(:wayland, url) do
    wait_for_weston = fn ->
      # Weston logs that there's no display
      Display.wait(log?: false)
      wait_for_path(@wayland_socket)
    end

    [
      {DisplayMonitor, status_dir: Display.status_dir()},
      weston(),
      dbus(),
      cog(["--platform=wl", url], [{"WAYLAND_DISPLAY", @wayland_display}], wait_for_weston)
    ]
  end

  defp weston() do
    args = [
      "--shell=kiosk-shell.so",
      "--socket=#{@wayland_display}",
      "--config=#{@weston_config}",
      "--continue-without-input"
    ]

    daemon(:weston, "weston", args,
      logger_fun: &WestonLog.log/1,
      env: [{"XDG_RUNTIME_DIR", @runtime_dir}],
      wait_for: fn ->
        # After a crash, the old socket would make Cog start too early
        _ = File.rm(@wayland_socket)
        Process.sleep(@restart_delay)
        wait_for_card()
        Display.wait()
        File.write!(@weston_config, WestonConfig.render(outputs()))
      end
    )
  end

  # The modes are only complete if the display has been identified
  defp outputs() do
    status_dir = Display.status_dir()

    Map.new(Display.identify(status_dir), fn {connector, _edid} ->
      {connector, status_dir |> Display.modes(connector) |> Resolution.choose(@max_resolution)}
    end)
  end

  defp dbus() do
    args = ["--session", "--address=#{@dbus_session_bus_address}", "--nofork", "--syslog-only"]
    daemon(:dbus, "dbus-daemon", args, wait_for: fn -> Process.sleep(@restart_delay) end)
  end

  # The page cache keeps previous pages with all of their graphics memory, to make "back" faster.
  # A single page can use more than 1 GB, and the next page can then run out of memory. The
  # processes of previous websites are kept too. See c_src/wpe_process_cache_fix.c.
  @cog_options ["--enable-page-cache=false"]

  defp cog(args, env, wait_for_display) do
    env =
      [
        {"XDG_RUNTIME_DIR", @runtime_dir},
        {"DBUS_SESSION_BUS_ADDRESS", @dbus_session_bus_address}
      ] ++ env ++ timezone() ++ browser_fix() ++ Myelin.browser_env(extra: [@myelin_scripts])

    daemon(:cog, "cog", args ++ @cog_options ++ Myelin.browser_args(),
      env: env,
      wait_for: fn ->
        Process.sleep(@restart_delay)
        MyelinScripts.copy!(@myelin_scripts)
        wait_for_card()
        wait_for_path(@dbus_socket_path)
        wait_for_display.()
      end
    )
  end

  # Without this, the browser can crash when it leaves another website, and loses the next page.
  # See c_src/wpe_dmabuf_fix.c.
  if Mix.target() == :host do
    defp browser_fix(), do: []
  else
    @browser_fixes ["wpe_dmabuf_fix.so", "wpe_process_cache_fix.so"]
                   |> Enum.map(&"priv/native/#{Mix.target()}/#{&1}")
    defp browser_fix(),
      do: [
        {"LD_PRELOAD", Enum.map_join(@browser_fixes, ":", &Application.app_dir(:kiosk_demo, &1))}
      ]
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

  # The browser has its own list of timezones, and only needs the name
  defp timezone() do
    case Settings.timezone() do
      nil -> []
      name -> [{"TZ", name}]
    end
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
