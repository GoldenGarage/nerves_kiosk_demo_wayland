<!--
  SPDX-FileCopyrightText: None
  SPDX-License-Identifier: CC0-1.0
-->
# History

How this fork developed from [kiosk_demo](https://github.com/nerves-web-kiosk/kiosk_demo)
v0.5.2, newest step first. Each entry explains what changed, why, how it was checked, and
where to read more.

[CHANGELOG.md](CHANGELOG.md) is the original project's list of releases.

## Taking changes into the original project

Each code commit does one thing, includes its tests, and can be cherry-picked to the original
v0.5.2. If it needs another commit, its message says which one. Changes to this file and to the
README are in commits of their own, so they don't get in the way. Security fixes come first
and don't depend on anything.

The titles below are the titles of the commits. To find one:

```sh
git log --oneline --grep='Fix script injection'
```

## Only tell trusted pages about the screensaver

**What changed.** The screensaver, and other scripts of Myelin, only send their events to pages in Myelin's
`trusted_origins`. That's the kiosk's own address. The scripts can still tell each other on any page.

**Why.** Myelin sends these events to the server of every page that uses LiveView. A LiveView that doesn't know them
crashes. Livebook did, each time the screensaver started or stopped.

**How it was checked.** In QEMU, a trusted page gets the event of the screensaver. A page that isn't trusted doesn't, and
the screensaver still appears there. Without the fix, both pages get it.

**What didn't work.** Myelin has no setting for this, and the function that sends the events is compiled into its library.

**Good to know.** The browser gets copies of Myelin's scripts in `/run/myelin` with one more line. They're made each time
the browser starts, so a new version of Myelin or a script in `extra_dirs` is used as before. If Myelin fixes this, the
commit can be reverted.

**References**

- [Myelin: Talking to a LiveView](https://hexdocs.pm/myelin/readme.html#talking-to-a-liveview)

## Choose the timezone in "mix burn"

**What changed.** `mix burn` writes the timezone of the computer to the MicroSD card, or the one in
`NERVES_KIOSK_TIMEZONE`. Web pages then show that time.

**Why.** The clock of the screensaver showed the time in UTC.

**How it was checked.** In QEMU, a web page with `America/Los_Angeles` is 8 hours behind UTC in January and 7 in July.
Burning to an image file wrote the computer's timezone, and stopped when the name had a mistake.

**Good to know.** The device has no timezone files. The browser's library ICU has its own list, so it only needs the name
in the variable `TZ`. Times in the log and in Elixir are still in UTC. A MicroSD card that was written before this has no
timezone, and `mix upload` doesn't add one.

**References**

- [ICU: Time zones](https://unicode-org.github.io/icu/userguide/datetime/timezone/): how the browser finds the timezone.

## Connect WiFi again after it stopped trying

**What changed.** `KioskDemo.WiFiReconnector` asks for a new connection when WiFi has had none for about 30 seconds.

**Why.** Sometimes an access point rejects the kiosk. After that, `wpa_supplicant` stayed disconnected and didn't try
again. Without Ethernet, nobody could reach the kiosk until it was restarted.

**How it was checked.** On a Raspberry Pi 400, WiFi was turned off for three minutes 105 times, with the fix on and off
alternately. It got stuck four times. With the fix, it came back three of three times after 33 seconds. Without it, it
was still off after two minutes. In the other cases, the fix made no difference.

**What didn't work.** Short breaks and new settings never caused the problem in 36 tries, so they couldn't show anything.

**Good to know.** It isn't known why the access point rejects the kiosk.

**References**

- [raspberrypi/linux#7823](https://github.com/raspberrypi/linux/issues/7823): a similar problem.

## Find websites without waiting for other lookups

**What changed.** `KioskDemo.NameServer` answers the browser's questions about names. It works on many at the same
time, asks all nameservers at once, and only asks the local network about `.local` names. The DNS bridge of
`mdns_lite` is turned off.

**Why.** With WiFi and Ethernet connected, websites took 17 to 28 seconds to load, or didn't load. The bridge
answers one question at a time, and asks the local network first, which takes half a second. When it was too slow,
programs asked again. 509 questions were waiting, and it never caught up.

**How it was checked.** On a Raspberry Pi 400 with both networks, a lookup takes about 3 ms, and 100 at once take
0.1 seconds. Three websites load in 0.8 to 3.5 seconds, three times in a row. A test in QEMU looks up 50 names at once,
with two nameservers that refuse.

It also ran for 9 hours on the Raspberry Pi 400, while each network was turned off for three minutes in every half
hour. None of 3242 lookups failed, and 99% took less than 0.2 seconds.

**What didn't work.** The first version used Erlang's list of nameservers. It's empty until Erlang looks up a name
itself. The list from VintageNet is always current.

**Good to know.** Every nameserver gets every question, also those of the other network. If one says that a name
doesn't exist, the others have 0.2 seconds to know better.

**References**

- [MdnsLite.DNSBridge](https://mdns-lite.hexdocs.pm/MdnsLite.DNSBridge.html): what was used before.
- [resolv.conf](https://man7.org/linux/man-pages/man5/resolv.conf.5.html): how the C library asks, and when it asks
  again.

## Free a page's memory when the kiosk leaves it

**What changed.** The browser doesn't keep previous pages in memory anymore. `--enable-page-cache=false`
turns off WebKit's page cache, and `c_src/wpe_process_cache_fix.c` turns off its cache for the processes
of previous websites.

**Why.** On a Raspberry Pi 400, the 3D circuit board on nerves-project.org uses 1.1 GB of graphics memory.
It stayed in use after the kiosk had left the page. A page has run out of memory in that situation.

**How it was checked.** On the Raspberry Pi 400, 3.2 GB were available after leaving nerves-project.org,
instead of 1.9 GB. Without either of the two changes, the page's memory stayed in use. A test in QEMU
checks that the old process ends, and fails without the library.

**What didn't work.** Cog's `--doc-viewer` is meant to turn off both caches. WebKit 2.50 only looks at that
setting when it creates its context, and Cog changes it later, so the processes stayed for five minutes.

**Good to know.** Going back to a previous website loads it again. With 2 GB of memory or less, WebKit
doesn't keep the processes anyway. The page that ran out of memory needed 1.9 GB itself, and that hasn't
been explained, so it could happen again.

**References**

- [WebProcessCache.cpp](https://github.com/WebKit/WebKit/blob/webkitgtk-2.50.5/Source/WebKit/UIProcess/WebProcessCache.cpp):
  when WebKit keeps a process, and for how long.
- [WebKitSettings:enable-page-cache](https://webkitgtk.org/reference/webkit2gtk/stable/property.Settings.enable-page-cache.html):
  what the page cache does.

## Open secure websites sooner after power-on

**What changed.** With an `https` page in `NERVES_KIOSK_URL`, the loading page waits until the website's
certificate has become valid. Before, it waited until `NervesTime` was synchronized, or for a minute.

**Why.** On a Raspberry Pi 400, the website opened 61 seconds after the start. The clock had been right
since about 28 seconds, but `NervesTime` only says so after more answers from the time servers.

**How it was checked.** Tests use a certificate and a clock in the past. On the Raspberry Pi 400, the
website was completely loaded after 18 to 19 seconds in 5 of 5 restarts.

**Good to know.** The kiosk remembers the time when it's turned off, so its clock is often good enough
before the time servers answer. The check only looks at the date. The browser still verifies the
certificate. After a minute, the page opens in any case, so that the browser can show what's wrong.

**References**

- [public_key](https://www.erlang.org/doc/apps/public_key/public_key.html): how the certificate is read.

## Choose an SSH key in "mix burn"

**What changed.** `NERVES_KIOSK_SSH_KEY` is a public key that can log in with SSH. If no password is
chosen, no password works then, not even "kiosk".

**Why.** A key can't be guessed, and the public part isn't a secret. The password is on the card in plain
text.

**How it was checked.** Tests in QEMU log in with two chosen keys, a different key, and passwords. A
Raspberry Pi 400 accepted a new key and refused "kiosk".

**Good to know.** A key with a mistake doesn't bring "kiosk" back, because nobody would notice that. The
log has an error, but nobody can log in, so the card has to be written again.

**References**

- [NervesSSH](https://nerves-ssh.hexdocs.pm/readme.html): how keys are configured.

## Show a plain page when something goes wrong

**What changed.** Error pages are a short message with a link to the home page.

**Why.** They showed source code, to anyone at the screen. The link is there because a kiosk has no back
button.

**How it was checked.** A test in QEMU and one on a Raspberry Pi 400 open a page that doesn't exist.

**References**

- [Phoenix.Endpoint](https://phoenix.hexdocs.pm/Phoenix.Endpoint.html): the `debug_errors` option.

## Only let the network open the kiosk's pages if that's turned on

**What changed.** Without `NERVES_KIOSK_LAN_ACCESS`, only the kiosk's own browser can open its pages.

**Why.** This fork is for kiosks in public places, and the pages have no login. This is a commit of its
own, like the ones for the developer pages and the Erlang distribution.

**Good to know.** A device that gets this with `mix upload` can't be opened from other computers any
more. To allow it, connect with SSH, run `Nerves.Runtime.KV.put("kiosk_lan_access", "true")` and restart
the device.

## Refuse LiveView connections from other websites

**What changed.** Only pages that come from this application can connect to LiveView.

**Why.** A website that the kiosk shows runs in the same browser, so it can connect to `localhost` even
if the network can't.

**How it was checked.** In QEMU and on a Raspberry Pi 400, a connection from the device's own address was
accepted, and one from `https://example.com` was refused.

**References**

- [Phoenix.Endpoint](https://phoenix.hexdocs.pm/Phoenix.Endpoint.html): the `check_origin` option.

## Choose in "mix burn" whether the network can open the kiosk's pages

**What changed.** With `NERVES_KIOSK_LAN_ACCESS=false`, the web server only listens on `127.0.0.1`.

**Why.** Everyone on the network could open the kiosk's pages.

**How it was checked.** A test in QEMU opens the page from inside and from outside, with both settings.
On a Raspberry Pi 400, another computer was refused, and the kiosk's own page still worked.

**What didn't work.** The address was first an option of the endpoint when it starts. Phoenix ignored it
without a message, because `config/phoenix/prod.exs` has priority. The test found that.

**References**

- [Bandit](https://bandit.hexdocs.pm/Bandit.html): the `ip` option.

## Only let other Erlang nodes connect if that's turned on

**What changed.** Without `NERVES_KIOSK_DISTRIBUTION`, devices don't start `epmd` or the Erlang
distribution.

**Why.** This fork is for kiosks in public places. This is a commit of its own, like the one for the
developer pages.

**Good to know.** `mix upload` still works. Only `mix upload.hotswap` needs the distribution.

## Create the Erlang cookie on each device

**What changed.** Each device creates its own cookie. Before, it was in the source code.

**Why.** The cookie is the only protection of the Erlang distribution, and everyone could read it.

**How it was checked.** On a Raspberry Pi 400 with the distribution turned on, the old cookie was
refused. `mix upload.hotswap` worked with the device's own cookie.

**Good to know.** Set `KIOSK_DEMO_COOKIE` only for `mix upload.hotswap`. `mix firmware` would put it into
the firmware file.

## Choose in "mix burn" whether other Erlang nodes can connect

**What changed.** With `NERVES_KIOSK_DISTRIBUTION=false`, the device doesn't start `epmd` or the Erlang
distribution, and doesn't advertise them on the network.

**Why.** A node with the right cookie can run any code as root. On a Raspberry Pi 400 with its own SSH
password, code from another computer ran without that password.

**How it was checked.** A test in QEMU checks both settings. On the Raspberry Pi 400, the same
connection failed afterwards.

**References**

- [Distributed Erlang](https://www.erlang.org/doc/system/distributed.html): what the cookie does, and
  why it isn't enough on a network that you don't trust.

## Find websites when WiFi and Ethernet are both connected

**What changed.** `mdns_lite` now passes names that it doesn't know to the other nameservers.

**Why.** With WiFi and Ethernet connected, links to websites failed right away. `/etc/resolv.conf` had
four nameservers, but the C library that the browser uses only tries three. The first was `mdns_lite`,
which refused. The next two belonged to the WiFi network, and refused requests that came through
Ethernet. The fourth one would have worked.

**How it was checked.** On a Raspberry Pi 400 with both connected, GitHub failed before and loads now. A
test in QEMU puts two broken nameservers before a working one.

**What didn't work.** Looking up names in Elixir found nothing wrong, because Erlang tries all
nameservers.

**Good to know.** `mdns_lite` first asks the local network, so each new name takes about half a second.
It did that before too.

**References**

- [resolv.conf](https://man7.org/linux/man-pages/man5/resolv.conf.5.html): the limit of three
  nameservers.
- [MdnsLite.DNSBridge](https://mdns-lite.hexdocs.pm/MdnsLite.DNSBridge.html): the option.

## Turn developer pages off by default

**What changed.** Without `NERVES_KIOSK_DEV_PAGES`, devices don't have LiveDashboard and the GPIO page.

**Why.** This fork is for kiosks in public places. This is a commit of its own, so that the original
project can take the choice without the new default. "mix phx.server" on a computer still has them.

**Good to know.** A device that gets this with `mix upload` loses the pages. To turn them on, connect
with SSH and run `Nerves.Runtime.KV.put("kiosk_dev_pages", "true")`.

## Choose in "mix burn" whether developer pages are available

**What changed.** With `NERVES_KIOSK_DEV_PAGES=false`, LiveDashboard and the GPIO page return 404, and
the home page doesn't link to them.

**Why.** LiveDashboard can stop processes, and the GPIO page controls hardware. Anyone at the screen
could use them, and anyone on the network.

**How it was checked.** Tests open each page with both settings. The separate commit "Check the SSH
password and the developer pages in QEMU" does it with the real firmware.

**Good to know.** These pages have a `live_session` of their own. An open LiveView can move to another
one of the same `live_session` without a new request, which would skip the check.

**References**

- [live_session](https://phoenix-live-view.hexdocs.pm/Phoenix.LiveView.Router.html#live_session/3): why
  it matters for access.
- [LiveDashboard](https://phoenix-live-dashboard.hexdocs.pm/Phoenix.LiveDashboard.html): what it can do.

## Choose the SSH password in "mix burn"

**What changed.** `NERVES_KIOSK_PASSWORD` replaces the password "kiosk". The home page and the SSH
prompt only mention "kiosk" while it works, and the log has a warning.

**Why.** SSH gives full control of the device, and everyone can read the default password.

**How it was checked.** A test in QEMU chooses a password with quotes, spaces, `$`, a backslash and
`é`. SSH accepts it, and refuses "kiosk". A Raspberry Pi 400 did the same with a password that was
changed over SSH.

**Good to know.**

- `config/runtime.exs` sets the password, because it runs before SSH starts. If the application did
  it, "kiosk" would work for a moment after each start.
- The password is on the card in plain text, like the WiFi passphrase.
- If the settings can't be read, no password works. SSH then needs a key, and this project has none.
- To change it later, use the prompt that `ssh` opens. In code that's sent as `ssh HOST 'code'`,
  letters like `é` are stored wrongly, and the password doesn't work.
- The password alone wasn't enough. "Choose in "mix burn" whether other Erlang nodes can connect"
  closes another way in.

**References**

- [NervesSSH](https://nerves-ssh.hexdocs.pm/readme.html): how passwords are configured.

## Run animations at full speed with Wayland

**What changed.** Weston starts to draw each picture 15 ms before the display needs it, instead of
7 ms. The setting is `repaint-window` in the file that `KioskDemo.WestonConfig` writes.

**Why.** On a Raspberry Pi 400, animations ran at 30 frames per second. When Weston starts too late,
it misses the display's next picture and has to wait for the one after that. After the mouse was
moved, it was 60, because Weston skips a step while the mouse pointer is visible.

**How it was checked.** An animated page counted its frames on a Raspberry Pi 400 with a 1280x1024
display. Weston was started 8 times, with different values in turn:

| `repaint-window` | Starts | Mouse not used yet | Mouse moving |
|---|---|---|---|
| 7 ms, Weston's default | 2 | 30 | 59 to 60 |
| 10 ms | 2 | 58 to 60 | 60 |
| 12 ms | 1 | 58 to 60 | 60 |
| 15 ms | 3 | 58 to 60 | 60 |

**Good to know.** 10 ms was enough here. 15 ms leaves time for displays with more pixels, which
weren't measured. The disadvantage is that a picture can be up to 8 ms older when it's shown. `drm`
doesn't use Weston, and had 60 frames per second before.

**What didn't work.** The first idea was that Weston shows the browser's picture without drawing it
until the mouse is moved. `weston-debug drm-backend` showed that it draws in both cases.

**References**

- [weston.ini](https://man.archlinux.org/man/weston.ini.5): the `repaint-window` setting.

## Drop Weston's messages about duplicate scroll events

**What changed.** `KioskDemo.WestonLog` logs what Weston prints, except `unknown libinput event`
with the numbers 404 to 406.

**Why.** libinput reports scrolling twice, in an old and in a new way. Weston 15 only knows the old
one, and logged a message for every step of the mouse wheel. Scrolling works.

**How it was checked.** On a Raspberry Pi 400, 10 steps of the wheel were written to the mouse's
device file. Weston logged 10 messages without the filter, and none with it.

**References**

- [libinput's wheel API](https://wayland.freedesktop.org/libinput/doc/latest/wheel-api.html): why
  there are two events.

## Drop the kernel's swiotlb messages

**What changed.** `KioskDemo.LogFilter` drops "swiotlb buffer is full" and the count of these
messages that the kernel left out. `KioskDemo.LogFilter.uninstall/0` shows them again.

**Why.** On a Raspberry Pi 400, all 1024 lines in `RingLogger` were these messages. Anything that
could have explained a real problem was gone.

**How it was checked.** Tests check which messages are dropped. On the Raspberry Pi 400, an animated
page ran at 59 frames per second while the messages were logged, so they don't slow it down.

**What didn't work.** Two of Weston's settings looked like a way to avoid the messages:

- With `WESTON_FORCE_RENDERER=1`, Weston crashes when the mouse moves.
- `WESTON_DISABLE_GBM_MODIFIERS=1` seemed to help, but the messages came back. Whether they appear
  depends on where in memory a picture is, which changes with each start. Compare several starts.

**Good to know.** With Wayland, animations only ran at 30 frames per second until the mouse was moved
for the first time, and at 60 after that. It has nothing to do with these messages, and was solved
in "Run animations at full speed with Wayland".

**References**

- [swiotlb](https://docs.kernel.org/core-api/swiotlb.html): how the kernel copies data for hardware
  that can't read all memory.
- [Issue 7816](https://github.com/raspberrypi/linux/issues/7816) of the Raspberry Pi kernel: old
  pictures can be shown since Linux 6.18.65. Look there if the picture flickers.
- [Issue 233](https://github.com/nerves-project/nerves_system_rpi4/issues/233) of
  `nerves_system_rpi4`: the same messages in 2024.

## Let only udevd manage input devices

**What changed.** One setting in `config/target.exs` tells `NervesUEvent` to leave `/run/udev` to
`udevd`. The separate commit "Check in QEMU that only udevd manages input devices" has a test.

**Why.** Both programs find out what kind of input device was connected, write that to `/run/udev`,
and tell other programs. `NervesUEvent` does that unless `udevd` is running already, but here it
starts first. If its process for this restarts, it also deletes everything that `udevd` wrote.

**How it was checked.** On a Raspberry Pi 400, the USB mouse was disconnected and connected 8 times
in software. Before, each connection was announced twice, and the file about the mouse was empty or
incomplete for about 30 ms. Now it's announced once, and the file is complete from the start.

**Good to know.** Nobody has seen a mouse or keyboard fail because of this. Weston added the mouse
once in both cases. Messages like `Input device added` are no longer in the log, because
`NervesUEvent` wrote them.

**What didn't work.** `NervesUEvent` 0.1.8 can't replace `udevd` yet. In the project `game_base`,
mouse and keyboard worked without `udevd`, but Weston didn't notice changes to the display.

**References**

- [NervesUEvent](https://nerves-uevent.hexdocs.pm/readme.html): the `manage_udev` setting.
- [libinput](https://wayland.freedesktop.org/libinput/doc/latest/device-configuration-via-udev.html):
  what Weston reads from udev.

## Fill large displays when the kiosk starts

**What changed.** The browser always starts on the loading page, which then opens the kiosk's page.
Before, only websites were opened that way.

**Why.** WebKit starts with a size of 1024x768. On a larger display, the lower right corner of the
first page can stay black, until something there changes or another page is opened. The home page of
this project isn't affected, but the page that you replace it with could be.

**How it was checked.** On a Raspberry Pi 400 with a 1280x1024 display and Wayland, Weston took
pictures of the first page. Two simple static pages had a black corner of 256x256 pixels in all 10
starts. Through the loading page, the same pages filled the display in all 14 starts. A test checks
that the browser starts on the loading page. This wasn't tried with `drm`.

**What didn't work.** The home page never showed the problem, in 17 starts of the browser. It took a
page without any changes after loading to see it. The virtual machine's display isn't high enough.

**Good to know.** Weston only allows pictures when it's started with `--debug`. Then
`weston-screenshooter` on the device saves one. Don't leave that on, because every program that uses
Weston can take pictures then.

**References**

- [weston(1)](https://man.archlinux.org/man/weston.1): the `--debug` option.

## Use 1920x1080 on 4K displays with Wayland

**What changed.** Weston uses a lower resolution for displays with more than 1920x1200 pixels. It
prefers one with the same shape, so that the picture isn't stretched.

**Why.** With its default settings, a Raspberry Pi 4 only shows 30 frames per second on a 4K
television. It also has to draw four times as many pixels, and text and buttons are tiny.

**How it was checked.** Tests choose a resolution from the list of a real 4K television. On a
Raspberry Pi 400, Weston used 1024x768 on a 1280x1024 display when its configuration file said so.
It hasn't been tried on a 4K display with this project yet.

**Good to know.** The limit is `@max_resolution` in `KioskDemo.KioskSupervisor`. It has no effect
with `drm`.

**References**

- [weston.ini](https://man.archlinux.org/man/weston.ini.5): the `mode` setting of an output.
- [config.txt](https://www.raspberrypi.com/documentation/computers/config_txt.html): `hdmi_enable_4kp60`
  is what a Raspberry Pi 4 needs for 60 frames per second in 4K.

## Keep the page when the display is unplugged

**What changed.** Weston keeps its screen while the display is unplugged. `KioskDemo.DisplayMonitor`
restarts Weston when a different display is connected, so that its resolution is used.

**Why.** Weston removed the screen, and crashed after the display was connected again. The page was
loaded again then, and whatever the user had done on it was lost.

**How it was checked.** On a Raspberry Pi 400, the kernel was told three times that the display was
gone and then back, while the mouse moved, followed by a click. The page and all programs stayed.
Without the fix, Weston crashed all three times. It hasn't been checked by pulling the real cable.

**Good to know.** To repeat this over SSH, write `off` and then `detect` to
`/sys/class/drm/card1-HDMI-A-2/status`. The numbers can be different on your device.

**References**

- [weston.ini](https://man.archlinux.org/man/weston.ini.5): the `force-on` setting is described in
  [weston-drm](https://man.archlinux.org/man/weston-drm.7).

## Wait for a display, and keep retrying

**What changed.** The browser and Weston wait until a display is connected. A program that keeps
failing is started again about once a second, forever.

**Why.** Without a display, the programs exited. After a few tries, the application stopped and the
device rebooted, again and again.

**How it was checked.** Tests use a folder that looks like the kernel's. On a Raspberry Pi 400, the
programs were started while the kernel was told that there's no display. Nothing failed, one message
was logged, and the page opened when the display was back.

**References**

- [Supervisor](https://hexdocs.pm/elixir/Supervisor.html): `max_restarts` and `max_seconds`.

## Fix empty pages after visiting another website

**What changed.** A small library is loaded into Cog, and replaces a faulty function of
WPEBackend-fdo 1.16.1. The Makefile builds it for each device.

**Why.** After the browser had shown an outside page, this application's pages stayed empty until
the browser was restarted. `KioskDemo.nerves_project_org/0` and then `KioskDemo.home/0` was enough.
It happens with `wayland` and with `drm`, so the original project has this problem too.

**How it was checked.** On a Raspberry Pi 400, the browser opened the home page, an outside page and
the home page again. Without the fix, the last page didn't connect to the application. With it, it
did, on both platforms. QEMU doesn't show the problem, so there's no automatic test.

**Good to know.** Remove this when the Nerves systems include a fixed WPEBackend-fdo.
`c_src/wpe_dmabuf_fix.c` says what to remove.

**References**

- [Issue 207](https://github.com/Igalia/WPEBackend-fdo/issues/207): the cause, and the message
  `Failed to bind wl_compositor` in the log.
- [Pull request 208](https://github.com/Igalia/WPEBackend-fdo/pull/208): the proposed fix, which
  was still open on 2026-12-29.

## Use Wayland by default

**What changed.** Without `NERVES_KIOSK_PLATFORM`, this fork uses Wayland.

**Why.** A working mouse is its purpose. This is a commit of its own, so that the original project
can take the choice without the new default.

## Offer Wayland, so that the mouse works

**What changed.** `NERVES_KIOSK_PLATFORM=wayland` starts Weston and runs the browser inside it.
`drm` draws directly to the display, as before.

**Why.** When Cog draws directly to the display, there's no pointer and clicks do nothing. Weston
costs some speed, so it's a choice.

**How it was checked.** In QEMU, the pointer appears, and a click on "Open GPIO Control" opens the
page. That test is the separate commit "Check in QEMU that the mouse works with Wayland".

On a Raspberry Pi 400 with a 1280x1024 display, movements and clicks were written to the device
file of its USB mouse. The browser received them at the right position, and buttons opened their
pages.

**Good to know.** Change the platform with `mix burn` or before a restart. After switching from
`drm` to `wayland` while the device was running, Weston crashed once when the mouse moved. It
started again by itself. It was the crash that "Keep the page when the display is unplugged" is
about, but that change wasn't tested with a switch of the platform.

**What didn't work.** The first version of the test jumped straight to the button and clicked. The
browser received the click at the top left of the page. Cog only learns the position when the
pointer moves inside its window, so the test moves twice. People always do.

**References**

- [Use Cog's DRM backend for performance](https://github.com/nerves-web-kiosk/kiosk_demo/issues/55):
  what Weston costs. One page went from 57 to 35 frames per second.
- [Weston](https://wayland.pages.freedesktop.org/weston/): the compositor. Its kiosk shell shows
  one program on the whole screen.
- [Cog](https://igalia.github.io/cog/): its `wl` and `drm` platforms.

## Wait for the network before opening the kiosk's page

**What changed.** The loading page shows "Waiting for example.com…" and tries again every two
seconds, until the website accepts connections. For `https`, it also waits until the clock is
set, but at most a minute after the start.

**Why.** The browser starts before the network does. An outside page showed an error then, and
stayed there. A Raspberry Pi also doesn't know the time when it starts, and certificates are only
valid for some time. Some networks block time servers, so the clock can't be required forever.

**How it was checked.** In QEMU, a device started while its website was down. It showed the
message, and opened the page after the website was started. That test is the separate commit
"Check in QEMU that the kiosk opens the chosen page".

**Good to know.** Only `NERVES_KIOSK_URL` is checked. Otherwise, others could use the loading
page to find out what the device can reach. The page still shows an error if the network fails
later.

**References**

- [nerves_time](https://hexdocs.pm/nerves_time/readme.html): how a device without a battery for
  its clock gets the time.
- [The refresh instruction](https://developer.mozilla.org/en-US/docs/Web/HTML/Reference/Elements/meta/http-equiv):
  how the page tries again without a script.

## Choose the kiosk's page in "mix burn"

**What changed.** `NERVES_KIOSK_URL` sets the page to show, and `KioskDemo.home/0` returns to it.

**Why.** Showing another page needed a change in the code.

**How it was checked.** Tests cover missing and unusable addresses, which lead to the
application's own home page. Quotation marks, backslashes, `$` and `}` were written to a disk
image and stayed the same.

**Good to know.** The value is written to the MicroSD card, like the WiFi settings. It isn't part
of the firmware file, so that file can be shared.

**References**

- [fwup](https://github.com/fwup-home/fwup): the program that writes the card. `\${NAME}` in
  `config/provisioning.conf` is replaced when it does that, and `${NAME}` would be replaced when
  the firmware is built.

## Add a Content Security Policy

**What changed.** The browser refuses scripts that aren't part of the application. A script in a
template needs `nonce={@csp_nonce}`, and attributes such as `onclick` don't work any more.

**Why.** It's a second barrier. If a page has a mistake like the one in the loading page, a
foreign script still doesn't run.

**How it was checked.** Tests look for scripts without the nonce on every page. In QEMU, the home
page, the GPIO page and LiveDashboard work with the policy.

**Limits.** Styles in templates are still allowed, because LiveDashboard uses them. The policy
only covers this application's pages, not outside websites.

**References**

- [MDN: Content Security Policy](https://developer.mozilla.org/en-US/docs/Web/HTTP/Guides/CSP):
  how the policy and the nonce work.
- [LiveDashboard's router](https://phoenix-live-dashboard.hexdocs.pm/Phoenix.LiveDashboard.Router.html):
  `csp_nonce_assign_key` gives it the nonce.

## Create the secret key on each device

**What changed.** A device creates its own `secret_key_base` when it starts for the first time,
and keeps it in `/data/kiosk_demo`.

**Why.** All devices used the key from the public repository. It signs session cookies and
LiveView's tokens, so everyone could forge them.

**How it was checked.** In QEMU, the web server used the key from the file, only its owner could
read the file, and the key was the same after a reboot. If the key can't be stored, the device
logs an error and uses a temporary one.

**Good to know.** `config/runtime.exs` can't do this, because it runs before Nerves has mounted
the data partition.

**References**

- [Phoenix: Handling secrets](https://phoenix.hexdocs.pm/deployment.html#handling-of-your-application-secrets):
  why the key doesn't belong in the source code.

## Validate GPIO events

**What changed.** The GPIO page looks up directions, pull modes and values in fixed lists, and
ignores everything else.

**Why.** It converted what the browser sent with `String.to_atom/1`. Erlang never frees atoms and
stops when there are too many, so anyone who can open the page could stop the device. Other
unexpected values crashed the page.

**How it was checked.** Eight tests with unexpected values failed before and pass now. One of them
checks that no atom is created.

**References**

- [Erlang's system limits](https://www.erlang.org/doc/system/system_limits.html): there can be
  1,048,576 atoms by default.

## Check the kiosk in QEMU

**What changed.** `mix test --only qemu` starts the real firmware in a virtual machine, opens
two pages, and checks that the screen shows them. It keeps screenshots in `_build/qemu_test`.
`mix test` leaves this out, because it needs firmware and QEMU.

**Why.** Problems with the display used to need a person, a Raspberry Pi and a cable. Most of
the next steps change how pages get to the screen.

**How it was checked.** It takes about 10 seconds on a Raspberry Pi 5. When the second page was
replaced with the first one, the test failed as it should.

**Limits.** QEMU has a different graphics card, so a Raspberry Pi can still behave
differently. It has no WiFi, and nobody can unplug its display.

**What didn't work.**

- The boot loader of the QEMU system stops with `Linux kernel header magic isn't ARM\x64` when
  KVM is used on a Raspberry Pi 5. It probably reads old data from memory, but that wasn't
  investigated. The test starts the kernel directly.
- QEMU's `screendump` command answers `no surface` when the graphics card draws the picture.
  The test looks at the screen through VNC.

**References**

- [kiosk_system_qemu_aarch64](https://github.com/nerves-web-kiosk/kiosk_system_qemu_aarch64):
  the Nerves system for QEMU. Its `mix nerves.gen.qemu` was the start for the options used here.
- [QEMU's virt machine](https://www.qemu.org/docs/master/system/arm/virt.html): the simulated
  computer.
- [The Remote Framebuffer Protocol, RFC 6143](https://www.rfc-editor.org/rfc/rfc6143): what VNC
  sends. `KioskDemo.QEMU.Screen` has the small part that's needed for a picture.

## Run tests in CI

**What changed.** Tests cover the home page and the GPIO page. CI runs them,
and also fails if compiling shows a warning.

**Why.** There were four tests, all for error pages, and CI didn't run them. The next steps
change how pages are opened, so mistakes have to be noticed.

**How it was checked.** The tests pass, also when this commit is applied to the original on its
own. An unused alias gave a warning when compiling for a computer. It's gone.

**Good to know.** The configuration for tests selects simulated GPIOs, so tests can't touch real
pins when they run on a Raspberry Pi.

**References**

- [Testing LiveViews](https://hexdocs.pm/phoenix_live_view/Phoenix.LiveViewTest.html): how the
  tests open a page without a browser.
- [Circuits.GPIO](https://hexdocs.pm/circuits_gpio/readme.html): the section about testing
  describes the simulated GPIOs, which are wired in pairs.

## Return an error when the browser can't be reached

**What changed.** `KioskDemo.home/0`, `KioskDemo.change_url/1` and similar functions return
`{:error, reason}` when D-Bus isn't running or Cog isn't ready.

**Why.** They stopped the process that called them, such as an SSH session. The `:dbus` library
links its connection to every process that uses it, and the connection crashes when a call
fails. Each call now runs in a process of its own. The library's supervisor also gives up after
several failed calls. It's started again now.

**How it was checked.** Two tests without D-Bus failed before and pass now. In QEMU, an SSH
session that called `KioskDemo.home/0` without D-Bus ended before the next line, and now it
continues. That test is a separate commit, "Check in QEMU that SSH sessions survive a missing
browser", because it needs the QEMU check too.

**References**

- [Links between processes](https://www.erlang.org/doc/system/ref_man_processes.html#links):
  why a crash in one process stops another.
- [spawn_monitor](https://www.erlang.org/doc/apps/erts/erlang.html#spawn_monitor/1): how to
  notice a crash without being stopped by it.
- [erlang-dbus](https://github.com/lizenn/erlang-dbus): the library.

## Fix script injection in the loading page

**What changed.** The address of the next page is an escaped HTML attribute now, and not part
of the page's script. Addresses without a host, such as `https://`, are refused.

**Why.** `/loading?next=https://x/</script><script>alert(1)</script>` added its own script to
the page. JSON encoding made the address a valid JavaScript string, but a browser looks for
`</script>` before it reads any JavaScript. Everyone on the network can open this page.

**How it was checked.** Two tests with such addresses failed before and pass now. In QEMU, the
loading page still leads to the next page.

**Good to know.** The page still forwards to any `http` or `https` address, because
`KioskDemo.change_url/1` needs that.

**References**

- [OWASP: Cross-site scripting](https://owasp.org/www-community/attacks/xss/): what an attacker
  can do with an injected script.
- [OWASP: Preventing it](https://cheatsheetseries.owasp.org/cheatsheets/Cross_Site_Scripting_Prevention_Cheat_Sheet.html):
  why data belongs in quoted attributes and not in scripts.
- [Restrictions for script elements](https://html.spec.whatwg.org/multipage/scripting.html#restrictions-for-contents-of-script-elements):
  the part of the HTML standard that makes `</script>` inside a string dangerous.

## Explain what this fork is for

**What changed.** There's a new README. The original one is now
[README.orig.md](README.orig.md).

**Why.** This fork has a different purpose. The original stopped using Wayland to become
faster, and this fork brings it back as a choice, because a mouse doesn't work without it.

**How it was checked.** The original v0.5.2 firmware ran in QEMU. A click on "Open GPIO
Control" did nothing, and there was no pointer. After starting Weston by hand, and Cog inside
it, the same click opened the page.

**References**

- [Use Cog's DRM backend for performance](https://github.com/nerves-web-kiosk/kiosk_demo/issues/55):
  why the original stopped using Weston. One page went from 35 to 57 frames per second.
- [Have cog render directly to DRM](https://github.com/nerves-web-kiosk/kiosk_demo/pull/58):
  the change itself, which shows what has to come back.
- [Cog](https://igalia.github.io/cog/): the browser, and the ways it can reach a display.
