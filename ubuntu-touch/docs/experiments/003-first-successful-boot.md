# 003 - Ubuntu Touch boots

Date: 2026-09-19. Follows [002](002-initramfs-panic.md).

## What was done

1. `/data` reformatted from f2fs to **ext4**: `scripts/halium` mounts the
   partition without a type and then runs `e2fsck -y` on it.
2. Built `rootfs.img` (6 GB): Ubuntu Touch 26.04-1.x version 347 from the
   `26.04-1.x/arm64/android9plus/daily` channel, Halium GSI halium-13.0 build
   1050 (pinned by sha256), the device tarball and a version tarball.
3. Placed at `/data/rootfs.img`, checksum verified after the transfer.

## Result: the system boots

The initramfs trace runs to the end without a single error:

```
+ validate_init /sbin/init
+ run-init -n /root /sbin/init
+ mount -n -o move /run /root/run
+ exec run-init /root /sbin/init
```

The systemd journal then shows a full Ubuntu Touch: `ubuntu-phablet`,
`systemd`, `dbus`, `NetworkManager`, `wpa_supplicant`, `repowerd`, `URfkill`,
`aethercast`, `systemd-logind`. The touchscreen `mss_ts 4-0048` initialises
and both `wlan0` and `wlan1` are present.

The screen stays on the splash because the Android container did not come up -
see below.

## Where the journal lives

**Not in the image.** Ubuntu Touch keeps writable state on the data partition:
`/data/system-data/var/log/journal`. Inside `rootfs.img` the
`/var/log/journal` directory stays empty, which easily leads to the wrong
conclusion that nothing is being logged.

Read it on the host after `adb pull`:

```sh
journalctl -D journal --list-boots
journalctl -D journal -b 0 --no-pager
```

## CORRECTION: there was no shutdown after 200 seconds

The kernel console showed `systemd-shutdown` and
`sec_power_off: charger connected or power off failed(0), reboot!`, which was
recorded as a spontaneous shutdown blamed on a critical battery. The journal
says otherwise:

```
systemd-logind: Power key pressed short.
systemd-logind: Powering off...
```

The shutdown was initiated by the **owner pressing the power button** to get
into Download mode. The system had been running the whole time.

Only one thing from that entry survives: the Samsung kernel turns a shutdown
into a reboot while a cable is attached, hence `sec_power_off ... reboot!`.

## Defect 1: CONFIG_USER_NS was disabled

```
upower.service: Failed to set up user namespacing: Invalid argument
upower.service: Main process exited, code=exited, status=217/USER
```

and then:

```
repowerd: DefaultDaemonConfig: Failed to create HidlSystemPowerControl:
          SystemSuspend service not available
dbus: Failed to activate service 'org.freedesktop.UPower': timed out (25000ms)
```

The cause was our own configuration. `CONFIG_USER_NS` had been left off
following a note from the Sailfish port ("works without it, Waydroid declares
no `lxc.idmap`"). That may be true for their userspace. systemd in Ubuntu
isolates units with user namespaces, and without `USER_NS` they fail with
`217/USER` before starting.

Fixed by `CONFIG_USER_NS=y` in `kernel/config/30-containers.config`.

**General lesson:** a config note from another port cannot be carried over
without checking that the userspace matches. "Verify, do not assume" applies
to other people's verified facts as well.

## Defect 2: the Android container does not start

```
mount-android-partitions: Bind-mounting /android/data
mount-android-partitions: ln: Already exists
mount-android-partitions.service: Main process exited, code=exited, status=1/FAILURE
-> Dependency failed for lxc-android-config.service
```

`/usr/libexec/lxc-android-config/mount-android-partitions` runs under
`bash -eu`, so any failing command kills it. It dies on:

```sh
mkdir -p /userdata/android-data/cache
if [ -d /userdata/cache ]; then
    rm -rf /userdata/cache
fi
ln -s android-data/cache /userdata/cache
```

The consequences are visible throughout the journal:

* `/android/system/build.prop: No such file or directory` - `/android` empty;
* `wlbt: __mx140_request_file: vfs_stat() failed for /vendor/etc/wifi` - Wi-Fi
  cannot find its firmware because `/vendor` is not mounted;
* no HALs, therefore no display, therefore the frozen splash.

**Method note.** This was first "fixed" twice at the symptom level - cleaning
`/data/cache`, then `ln -sf` - and both were useless. Enabling `set -x`
immediately showed the real first failure,
`rm: cannot remove '/android/vendor': Read-only file system`, and the chain
behind it. Trace first, guess later.

## Defect 3: the USB gadget does not come up

```
ubports-usb-mod: configfs-gadget 13200000.dwc3: failed to start g1: -22
```

so there is neither adb nor ssh in the booted system. Same layer as the panic
handler crash in experiment 002. The gadget works in TWRP, so the hardware and
controller are fine - this is configuration.

Not fixed here; see [005](005-usb-gadget-reboot-loop.md), where the cause
turned out to be in the kernel's configfs gadget code.

Until then diagnosis went through the journal pulled from `/data` in TWRP,
which works without USB in the booted system.
