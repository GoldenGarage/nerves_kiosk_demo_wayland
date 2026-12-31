defmodule Mix.Tasks.Kiosk.TimezoneTest do
  # Not async, because it changes an environment variable
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  alias Mix.Tasks.Kiosk.Timezone

  @moduletag :tmp_dir
  @variable "NERVES_KIOSK_TIMEZONE"

  setup do
    before = System.get_env(@variable)
    System.delete_env(@variable)

    on_exit(fn ->
      if before, do: System.put_env(@variable, before), else: System.delete_env(@variable)
    end)
  end

  test "finds it in TZ, the link, or the file", %{tmp_dir: etc} do
    assert Timezone.find(nil, etc) == nil

    File.write!(Path.join(etc, "timezone"), "Europe/Berlin\n")
    assert Timezone.find(nil, etc) == "Europe/Berlin"

    # As on macOS
    File.ln_s!("/var/db/timezone/zoneinfo/America/New_York", Path.join(etc, "localtime"))
    assert Timezone.find(nil, etc) == "America/New_York"

    assert Timezone.find(":Asia/Tokyo", etc) == "Asia/Tokyo"
    # A rule or a file isn't a name
    assert Timezone.find("<-03>3", etc) == "America/New_York"
    assert Timezone.find("/etc/localtime", etc) == "America/New_York"
  end

  test "ignores a file that isn't a link", %{tmp_dir: etc} do
    File.write!(Path.join(etc, "localtime"), "TZif2")
    assert Timezone.find("", etc) == nil
  end

  test "keeps the chosen one" do
    System.put_env(@variable, "Europe/Paris")
    assert capture_io(fn -> Timezone.run([]) end) =~ "Europe/Paris"
    assert System.get_env(@variable) == "Europe/Paris"
  end

  test "refuses mistakes" do
    for name <- ["Los Angeles", "../../etc/passwd"] do
      System.put_env(@variable, name)
      assert_raise Mix.Error, ~r/isn't a timezone/, fn -> Timezone.run([]) end
    end
  end

  test "uses the one of this computer" do
    output = capture_io(fn -> Timezone.run([]) end)
    assert System.get_env(@variable) == Timezone.find()
    assert output =~ (Timezone.find() || "UTC")
  end

  test "mix burn runs it first" do
    assert ["kiosk.timezone", "burn"] = Mix.Project.config()[:aliases][:burn]
  end
end
