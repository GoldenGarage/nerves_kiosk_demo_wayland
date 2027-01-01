defmodule KioskDemo.KioskSupervisorTest do
  use ExUnit.Case, async: true

  alias KioskDemo.KioskSupervisor

  @url "http://localhost:4000/"

  defp programs(platform) do
    for %{id: id, start: {MuonTrap.Daemon, :start_link, [command, args, opts]}} <-
          KioskSupervisor.child_specs(platform, @url) do
      {id, command, args, Map.new(opts[:env] || [])}
    end
  end

  test "Cog draws directly to the display with drm" do
    assert [{:dbus, _, _, _}, {:cog, "cog", args, env}] = programs(:drm)
    assert ["--platform=drm", "--platform-params=renderer=gles", @url | _rest] = args
    refute is_map_key(env, "WAYLAND_DISPLAY")
  end

  test "Cog doesn't keep previous pages in memory" do
    for platform <- [:drm, :wayland] do
      {:cog, "cog", args, _env} = platform |> programs() |> List.keyfind(:cog, 0)
      assert "--enable-page-cache=false" in args
    end
  end

  test "Cog uses the copies of Myelin's scripts" do
    {:cog, "cog", _args, env} = :drm |> programs() |> List.keyfind(:cog, 0)
    assert String.ends_with?(env["MYELIN_PATH"], ":/run/myelin")
  end

  test "Cog is a client of Weston with wayland" do
    assert [{:weston, "weston", weston_args, weston_env}, {:dbus, _, _, _}, {:cog, _, args, env}] =
             programs(:wayland)

    assert ["--platform=wl", @url | _rest] = args
    assert "--socket=#{env["WAYLAND_DISPLAY"]}" in weston_args
    assert env["XDG_RUNTIME_DIR"] == weston_env["XDG_RUNTIME_DIR"]
  end

  test "Weston's output is filtered" do
    [_monitor, %{id: :weston, start: {_, _, [_, _, opts]}} | _rest] =
      :wayland |> KioskSupervisor.child_specs(@url) |> Enum.map(&Supervisor.child_spec(&1, []))

    assert opts[:logger_fun] == (&KioskDemo.WestonLog.log/1)
  end
end
