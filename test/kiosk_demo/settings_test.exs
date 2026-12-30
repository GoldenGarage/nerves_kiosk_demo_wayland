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

  test "developer pages" do
    assert Settings.dev_pages?(%{"kiosk_dev_pages" => " true "})
    refute Settings.dev_pages?(%{"kiosk_dev_pages" => "false"})
    assert Settings.dev_pages?(%{"kiosk_dev_pages" => ""}) == Settings.dev_pages?(%{})

    log = capture_log(fn -> refute Settings.dev_pages?(%{"kiosk_dev_pages" => "no"}) end)
    assert log =~ "NERVES_KIOSK_DEV_PAGES"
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
end
