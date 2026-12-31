defmodule KioskDemo.SettingsTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog

  alias KioskDemo.Settings

  doctest Settings

  test "nothing was chosen" do
    # An unset variable is stored as an empty value
    for kv <- [%{}, %{"kiosk_url" => ""}, %{"kiosk_url" => " "}] do
      assert Settings.url(kv) == Settings.default_url()
    end

    assert Settings.url() == Settings.default_url()
  end

  test "keeps every part of the address" do
    url = "http://192.168.1.10:8080/a%20b?c=1&d=%22#top"
    assert Settings.url(%{"kiosk_url" => url}) == url
  end

  test "chooses the platform" do
    default = Settings.platform(%{})
    assert Settings.platform(%{"kiosk_platform" => "drm"}) == :drm
    assert Settings.platform(%{"kiosk_platform" => " wayland "}) == :wayland
    assert Settings.platform(%{"kiosk_platform" => ""}) == default

    log =
      capture_log(fn -> assert Settings.platform(%{"kiosk_platform" => "x11"}) == default end)

    assert log =~ "NERVES_KIOSK_PLATFORM"
  end

  for {function, key, variable} <- [
        {:dev_pages?, "kiosk_dev_pages", "NERVES_KIOSK_DEV_PAGES"},
        {:distribution?, "kiosk_distribution", "NERVES_KIOSK_DISTRIBUTION"},
        {:lan_access?, "kiosk_lan_access", "NERVES_KIOSK_LAN_ACCESS"}
      ] do
    test "#{function} is true, false or the default" do
      check = fn kv -> apply(Settings, unquote(function), [kv]) end

      assert check.(%{unquote(key) => " true "})
      refute check.(%{unquote(key) => "false"})
      assert check.(%{unquote(key) => ""}) == check.(%{})

      log = capture_log(fn -> refute check.(%{unquote(key) => "no"}) end)
      assert log =~ unquote(variable)
    end
  end

  for url <- ["example.com", "file:///etc/shadow", "https://", "--help", "ht tp://x"] do
    test "refuses #{url}" do
      log =
        capture_log(fn ->
          assert Settings.url(%{"kiosk_url" => unquote(url)}) == Settings.default_url()
        end)

      assert log =~ "NERVES_KIOSK_URL"
    end
  end

  test "refuses a timezone that isn't a name" do
    for name <- ["Los Angeles", "/etc/passwd", "America/", "-08:00", "UTC\nX=1"] do
      log =
        capture_log(fn ->
          assert Settings.timezone(%{"kiosk_timezone" => name}) == nil
        end)

      assert log =~ "NERVES_KIOSK_TIMEZONE"
    end

    for name <- ["UTC", "Etc/GMT+8", "America/Argentina/Buenos_Aires", "America/Port-au-Prince"] do
      assert Settings.timezone(%{"kiosk_timezone" => name}) == name
    end
  end
end
