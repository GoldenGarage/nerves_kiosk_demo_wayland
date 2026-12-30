defmodule KioskDemo.SSHSettingsTest do
  use ExUnit.Case, async: true

  alias KioskDemo.Settings

  test "SSH keys" do
    blob = Base.encode64(<<11::32, "ssh-ed25519", 32::32, 1::256>>)
    key = "ssh-ed25519 #{blob} me@example.com"

    assert Settings.valid_ssh_keys?(%{"kiosk_ssh_key" => key <> "\n"})
    assert Settings.valid_ssh_keys?(%{"kiosk_ssh_key" => key <> "\n" <> key})
    refute Settings.valid_ssh_keys?(%{"kiosk_ssh_key" => key <> "\nssh-ed25519 AAAA"})
    refute Settings.valid_ssh_keys?(%{"kiosk_ssh_key" => "-----BEGIN OPENSSH PRIVATE KEY-----"})

    refute Settings.public_password?(%{"kiosk_ssh_key" => key})
    refute Settings.public_password?(%{"kiosk_ssh_key" => "a mistake"})
    assert Settings.public_password?(%{"kiosk_ssh_key" => " \n"})
  end
end
