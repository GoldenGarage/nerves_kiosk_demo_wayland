<!--
  SPDX-FileCopyrightText: None
  SPDX-License-Identifier: CC0-1.0
-->
# Nerves Kiosk Demo for Wayland

Turn a Raspberry Pi into a full-screen web kiosk that you can use with a mouse.

This is a fork of [kiosk_demo](https://github.com/nerves-web-kiosk/kiosk_demo), the
example application of the [Nerves Web Kiosk](https://github.com/nerves-web-kiosk)
project. The original instructions are in [README.orig.md](README.orig.md).

## Why this fork exists

The original draws web pages directly to the display. That's fast, and it's a good choice
for touchscreens and for displays that nobody touches. But there's no mouse pointer, and
clicks do nothing.

This fork has two goals:

1. **Mouse support.** Run the browser inside [Weston](https://wayland.pages.freedesktop.org/weston/),
   a Wayland compositor. Drawing directly stays available as an option.
2. **A kiosk without programming.** Choose the web page and the WiFi network when you write
   the MicroSD card.

It's built in small steps that the original project can take one by one.
[HISTORY.md](HISTORY.md) explains every step, with links to the background.

## What works today

| Feature | Status |
|---|---|
| Everything that the original does | Works |
| WiFi network chosen when writing the MicroSD card | Works, from the original |
| Web page chosen when writing the MicroSD card (`NERVES_KIOSK_URL`) | Works in QEMU and on a Raspberry Pi 400 |
| Mouse support with Wayland | Works on a Raspberry Pi 400 |
| Keeps its page when the display is unplugged | Works on a Raspberry Pi 400, tested in software |
| Display moved to the other HDMI port | Works on a Raspberry Pi 400. The kiosk starts again with its first page |
| 1920x1080 on 4K displays | Not tried on a 4K display yet |
| SSH password chosen when writing the MicroSD card (`NERVES_KIOSK_PASSWORD`) | Works in QEMU and on a Raspberry Pi 400 |
| SSH key chosen when writing the MicroSD card (`NERVES_KIOSK_SSH_KEY`) | Works in QEMU and on a Raspberry Pi 400 |
| Time of web pages in the timezone of the computer that wrote the MicroSD card (`NERVES_KIOSK_TIMEZONE`) | Works in QEMU |
| WiFi connects again after it stopped trying | Works on a Raspberry Pi 400 |
| Developer pages off, unless they're turned on (`NERVES_KIOSK_DEV_PAGES`) | Works in QEMU and on a Raspberry Pi 400 |
| No connections from other Erlang nodes, unless they're turned on (`NERVES_KIOSK_DISTRIBUTION`) | Works in QEMU and on a Raspberry Pi 400 |
| Pages only on the kiosk itself, unless the network is allowed (`NERVES_KIOSK_LAN_ACCESS`) | Works in QEMU and on a Raspberry Pi 400 |

**Choose an SSH key or your own password before you connect this to a network that you don't trust.**
Without one, anyone on the network can control the device with the password `kiosk`.

## How to use it

You need a Raspberry Pi 4, 400 or 5, a MicroSD card, and a computer with the
[Nerves tools](https://nerves.hexdocs.pm/installation.html). The versions of Erlang and
Elixir are in `.tool-versions`.

```sh
git clone https://github.com/GoldenGarage/nerves_kiosk_demo_wayland.git
cd nerves_kiosk_demo_wayland
export MIX_TARGET=rpi4  # or rpi5
export MIX_ENV=prod
mix setup
mix firmware

export NERVES_WIFI_SSID='network' NERVES_WIFI_PASSPHRASE='passphrase'
export NERVES_KIOSK_URL='https://example.com/'
export NERVES_KIOSK_SSH_KEY="$(cat ~/.ssh/id_ed25519.pub)"
mix burn
```

Without `NERVES_KIOSK_URL`, the kiosk shows its own home page, `http://localhost:4000/`. An
outside page opens as soon as the device can reach it.

Web pages show the time of your computer's timezone. For a kiosk somewhere else, choose another one with
`export NERVES_KIOSK_TIMEZONE=Europe/Berlin` before `mix burn`. `mix upload` doesn't change it.

For a touchscreen, or a display that nobody touches, `export NERVES_KIOSK_PLATFORM=drm` before
`mix burn` draws directly to the display. That's faster, but the mouse doesn't work.

`NERVES_KIOSK_SSH_KEY` is your *public* key, the file that ends in `.pub`. No password works then, so
only the owner of the key can log in. To allow several keys, put each one on its own line. If you
don't have a key, `ssh-keygen -t ed25519` creates one. If the key has a mistake, nobody can log in, and
you have to write the card again.

If you prefer a password, `export NERVES_KIOSK_PASSWORD='a password of your own'`. It's stored on the
card in plain text, like the WiFi passphrase, so don't reuse an important one. If you choose both, both
work. If you choose neither, the password is `kiosk`, which everyone knows.

LiveDashboard and the GPIO page are turned off, because they control the device. To try them,
`export NERVES_KIOSK_DEV_PAGES=true` before `mix burn`.

Only the kiosk itself can open its own pages. To open them from other devices on the network, at
`http://ADDRESS:4000/`, `export NERVES_KIOSK_LAN_ACCESS=true` before `mix burn`. There's no login, so
everyone on the network can open them then.

Connections from other Erlang nodes are turned off, because they can run any code. `mix upload`
doesn't need them, but `mix upload.hotswap` does. For that, `export NERVES_KIOSK_DISTRIBUTION=true`
before `mix burn`. Then run `KioskDemo.Distribution.cookie()` on the device with SSH, and use the
result on your computer:

```sh
KIOSK_DEMO_COOKIE='the cookie' mix upload.hotswap
```

`mix burn` erases the card, so check which one it asks about. These settings are only
written to the card. They don't become part of the firmware file, and `mix upload` can't change
them. To change one later, connect with SSH, enter this at the prompt, and the device restarts:

```elixir
Nerves.Runtime.KV.put("kiosk_password", "another password")
Nerves.Runtime.KV.put("kiosk_dev_pages", "true")
Nerves.Runtime.KV.put("kiosk_distribution", "true")
Nerves.Runtime.KV.put("kiosk_lan_access", "true")
Nerves.Runtime.reboot()
```

Then put the card into the Raspberry Pi, connect a display and turn it on.

To try the web pages on your computer, run `mix setup` and `mix phx.server` without
`MIX_TARGET`, and open <http://localhost:4000>.

## Testing

`mix test` checks the parts that run on any computer.

The firmware can also be tested without a Raspberry Pi to try it on. This starts it in a
virtual machine and looks at the screen:

```sh
MIX_TARGET=qemu_aarch64 MIX_ENV=prod mix do deps.get + assets.build + firmware
mix test --only qemu
```

It needs 64-bit ARM Linux, for example on a Raspberry Pi 5, with QEMU and `fwup`. On Debian:

```sh
sudo apt install qemu-system-arm qemu-system-gui qemu-system-modules-opengl unzip
sudo usermod -aG kvm,render "$USER"  # then log in again
```

## License

[CC0-1.0](LICENSES/CC0-1.0.txt), like the original. A few files from other projects have
their own licenses, see `REUSE.toml`.
