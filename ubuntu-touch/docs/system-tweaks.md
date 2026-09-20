# System tweaks

Every file under `overlay/system/` and why it is there. Each entry names the
symptom it removes; without it, that symptom comes back.

## Container mount hooks

### `var/lib/lxc/android/a51-mount-hooks.sh`

Sourced from `/var/lib/lxc/android/mount.sh` (`lxc.hook.mount`), so it runs in
the container's own mount namespace before Android's init starts. That is why
these are bind mounts made here rather than files in the overlay: `/vendor`
and `/system` are mounted inside that namespace, and a bind made on the host
is not visible there. `/vendor` being read-only does not matter - a bind mount
sits on top and does not touch the underlying filesystem.

`build-rootfs-image.sh` appends the sourcing line to `mount.sh`, which comes
from the `lxc-android-config` package and is replaced on upgrades.

**`usb.rc.empty` over `/vendor/etc/init/init.exynos9611.usb.rc`.** The vendor
file creates, on `on init`, the same gadget usb_moded uses:
`/config/usb_gadget/g1`, its own `configs/b.1`, the configuration string
`"Conf 1"` and symlinks for `ffs.adb`, `ffs.mtp`, `acm.0`, `uts.0`,
`conn_gadget.0`, `ss_mon.0`. usb_moded builds `configs/c.1` in the same `g1`.
Two owners of one gadget is a race regardless of the kernel side. The A50 port
does the same; there the symptom was different -
`f_conn_gadget.c` calls `misc_register()` on a static `miscdevice` with no
already-registered guard, which makes `misc_list` circular and hangs every
misc-device open.

**`empty-manifest.xml` over
`/vendor/etc/vintf/manifest/vaultkeeper_manifest.xml`.** That file is zero
bytes on this device - multidisabler truncates rather than deletes. libvintf
cannot parse an empty XML file, and a failure in any fragment makes
`VintfObject::GetDeviceHalManifest()` return nullptr for the whole manifest.
hwservicemanager then answers EMPTY to `getTransport` for every vendor HAL:

    E HidlServiceManagement: Service android.hardware.wifi@1.6::IWifi/default
      must be in VINTF manifest in order to register/get.

For graphics this does not look like a manifest problem at all. The compositor
finds its driver (priority 272), loads `hwcomposer.exynos9611.so`, reads
`FBIOGET_VSCREENINFO`, and then dies on `gralloc-mapper is missing` - because
`android.hardware.graphics.mapper@2.0::IMapper` is declared passthrough but
the transport comes back EMPTY, so the passthrough branch is never tried
(strace shows no attempt to open `mapper@2.0-impl-2.1.so`).

The tell: only framework services (`android.hidl.*`,
`android.system.suspend`) are registered in hwservicemanager and not a single
vendor one.

## Device permissions

### `usr/lib/udev/rules.d/99-a51-graphics.rules`

`/dev/ion` at mode 0666. This 4.14 kernel predates dma-buf heaps, so legacy
ION is the only buffer allocator Mali's gralloc has, and the node is created
`0600 root:root`. The compositor runs as root and worked; the greeter runs as
uid 108 and failed in a loop with `buffer allocation failed`, which looks like
a broken display while the display stack is fine.

### `usr/lib/udev/rules.d/99-a51-binder.rules`

`/dev/binder`, `/dev/hwbinder` and `/dev/vndbinder` at 0666. Stock Android's
ueventd sets all three that way; the rules generated from the GSI's ueventd.rc
miss them.

### `usr/lib/udev/rules.d/99-a51-gnss.rules`

`/dev/gnss_ipc` as `0660 system:system`. The vendor's own `init.gps.rc` asks
for exactly that, and its `gpsd` runs as user `gps` with group `system`, so it
reaches the node through the group. The `post-fs-data` block that would apply
it never runs in a Halium container.

## Static TLS for libhybris

### `usr/lib/systemd/user-environment-generators/60-a51-static-tls`

Sets `GLIBC_TUNABLES=glibc.rtld.optional_static_tls=8192` for the user session
manager, so apps and the on-screen keyboard inherit it. Without it they die
immediately:

    ERROR: Failed to load hybris linker for Android SDK version 29:
    /usr/lib/aarch64-linux-gnu/libhybris/linker/q.so:
    cannot allocate memory in static TLS block

libhybris loads Android's bionic linker inside a glibc process; bionic's libc
reserves static TLS and glibc's static TLS block is too small. The standard
`LD_PRELOAD=libtls-padding.so` is present but its reserve is not enough for
`q.so`.

### `etc/default/lsc-wrapper.d/60-a51.conf`

The same variable for the system compositor. It needs its own copy because
`lsc-wrapper` is the only thing that reads this directory, and it runs before
the user session exists.

## Lomiri shell units

### `etc/systemd/user/lomiri-*.service.d/50-a51-shell.conf`

`UnsetEnvironment=GLIBC_TUNABLES` - the shell does not need it, and it is one
fewer unknown in its environment.

`Type=simple` instead of the shipped `Type=notify` is a **workaround, not a
fix**. lomiri renders and works, but never sends `sd_notify(READY)`, so the
unit stays `activating` forever. While it does, every session unit ordered
after it - indicators, maliit, app launching - sits in the queue and never
starts. The reason the notification does not arrive has not been found; when
it is, this line should go.

## Services that block or spin

### `etc/systemd/system/biometryd.service` -> `/dev/null`

**This is what made the boot look endless.** From "systemd reached
graphical.target" to the shell's first frame took about three minutes, with
the spinner on screen the whole time. The journal shows how it ended:

    lomiri: Dbus error: QDBusError("org.freedesktop.DBus.Error.NoReply", ...)
    lomiri: Dbus error: NoReply
    lomiri: Input device added: "sec_touchscreen" ...
    lomiri: [PERFORMANCE]: Last frame took 132 ms to render.

The shell makes a blocking D-Bus call, gets no reply and waits out the
timeout; only then does it render. The callee is `biometryd`
(`Type=dbus`, `com.ubports.biometryd.Service`) - the lock screen asks it about
fingerprints. It cannot start here: the biometrics HAL is not running in the
container, the process exits with code 78 (EX_CONFIG), never takes its bus
name, and systemd restarts it in a loop (13 times in one boot).

Masking changes the behaviour: D-Bus activation fails immediately instead of
hanging, and the shell handles the error and moves on. Result: **32 seconds**
from power-on to first frame instead of three minutes.

Remove the symlink once the fingerprint HAL works. At that point the AppArmor
bypass from the A50 port
(`BIOMETRYD_DBUS_SKELETON_IS_RUNNING_UNDER_TESTING=1`) will probably be needed
too, since this kernel has no AppArmor.

### `etc/systemd/user/lomiri-telephony-service-handler.service` -> `/dev/null`

The same mechanism: the shell activates `com.lomiri.TelephonyServiceHandler`,
which cannot start because RIL does not work - the container logs
`RILClient: Connect_RILD_Internal: Connecting failed. Connection refused(111)`
forever. Unmask together with telephony.

### `etc/systemd/system/lomiri-location-service.service.d/50-a51-no-boot-block.conf`

`TimeoutStartSec=20`, `Restart=no`. The service hangs at
`Instantiating and configuring: gps::Provider` because there is no GNSS HAL in
the container, and `multi-user.target` was reached at the exact moment systemd
gave up on the default 90-second timeout - 90 of the 112 seconds of userspace
boot were this one service.

Separately: the vendor's `/vendor/bin/hw/gpsd` only starts after
`setprop service.bootanim.exit 1`, because it waits for a boot animation that
a container never runs. With the property set it starts and binds `@GNSSND`,
but the HAL itself is still absent.

### `etc/systemd/system/bluebinder.service.d/50-a51-no-restart-storm.conf`

`Restart=no`. `CONFIG_BT` is not enabled in this kernel, so there is no
Bluetooth stack and no `/dev/rfkill` to proxy. The service was restarting
every 1.5 seconds indefinitely:

    bluebinder.service: Scheduled restart job, restart counter is at 13.
    bluebinder[5195]: Failed to open /dev/rfkill 2: No such file or directory
    bluebinder.service: Failed with result 'protocol'.

Delete the drop-in when a kernel with Bluetooth ships.

## Writable root and its size

### `etc/systemd/system/a51-rw-root.service`

Remounts `/` read-write after `systemd-remount-fs.service`.

The Halium initramfs generates `/etc/fstab` at every boot
(`process_bind_mounts` writes `/run/image.fstab` and bind-mounts it) and
**unconditionally** puts `/dev/root / rootfs defaults,ro` first - even when
the image is flagged `.writable_image` and the initramfs itself mounted it
read-write. systemd then applies that line. Editing the generated fstab is
pointless because it is recreated.

Without this, every `apt install` needs a manual `mount -o remount,rw /`, and
these appear:

    dockerd:    chmod /var/lib/docker: read-only file system
    containerd: chmod /var/lib/containerd: read-only file system
    NetworkManager: could not commit DNS changes: Could not unlink
                    /etc/.resolv.conf.NetworkManager: Read-only file system

The unit is conditional on `/.writable_image`, so a release image built
without that marker stays read-only.

### `etc/systemd/system/a51-grow-rootfs.service` and `usr/local/bin/a51-grow-rootfs.sh`

Grows `/userdata/rootfs.img` to 24 GB on first boot and resizes the filesystem
online. The image is built at 6 GB, which leaves about 1.6 GB free - not
enough for apt once Docker is installed - while the data partition it sits on
has over 100 GB free. Growing at build time is not an option because
`install-to-device.sh` pushes the whole file to the device.

The file is sparse, so it occupies only what is actually used.

## Docker

### `etc/docker/daemon.json`, `etc/containerd/config.toml`

Both daemons keep their state on `/userdata`, because the root filesystem is
read-only at the time they start and because container images do not belong in
a fixed-size root image.

### Unit symlinks in `etc/systemd/system/multi-user.target.wants/`

`install-extra-packages.sh` unpacks .deb files without running maintainer
scripts, so nothing enables these units or creates the `docker` group. The
symlinks are shipped here; the group, and `phablet`'s membership in it, are
created by the script. Without the membership, `docker ps` in the terminal on
the device answers `permission denied while trying to connect to the docker
API` - the socket is `srw-rw---- root:docker`.

## Miscellaneous

### `etc/default/usb-moded.d/device-specific-config.conf`

`USB_MODED_HW_ADAPTATION_ARGS="-f"`. usb_moded decides at startup whether a PC
is attached and never re-evaluates, so without `-f` it stays in charging mode
and the host sees only `SAMSUNG File-Stor Gadget` - no RNDIS and no adb. `-f`
is documented by usb_moded itself as "assume always connected".

### `etc/deviceinfo/devices/a51.yaml`

`GridUnit: 21` follows from `ro.sf.lcd_density=420` (8 dp at mdpi -> 8 * 420/160).

`QtWebEngineNoGpuCompositing: "true"` is read by
`/etc/profile.d/qtwebengine-gpu.sh` from `lxc-android-config`, which appends
`--disable-gpu-compositing` to `QTWEBENGINE_CHROMIUM_FLAGS`. Without it the
browser opens, the renderer process runs and the page stays blank. Setting the
environment variable directly does not work - that script overwrites it.
`--disable-gpu` is *not* needed; GPU rasterisation stays on.

Display cutouts are deliberately omitted.

## Files that cannot carry a reference to this document

Every other file under `overlay/system/` starts with a comment pointing here.
These cannot, so they are listed instead:

| File | Why | Section above |
|---|---|---|
| `etc/docker/daemon.json` | JSON has no comments, and dockerd rejects unknown keys | Docker |
| `etc/systemd/system/biometryd.service` | symlink to `/dev/null` | Services that block or spin |
| `etc/systemd/user/lomiri-telephony-service-handler.service` | symlink to `/dev/null` | Services that block or spin |
| `etc/systemd/system/multi-user.target.wants/a51-grow-rootfs.service` | enablement symlink | Writable root and its size |
| `etc/systemd/system/sysinit.target.wants/a51-rw-root.service` | enablement symlink | Writable root and its size |
| `etc/systemd/system/multi-user.target.wants/containerd.service` | enablement symlink | Docker |
| `etc/systemd/system/multi-user.target.wants/docker.service` | enablement symlink | Docker |
| `etc/systemd/system/multi-user.target.wants/docker.socket` | enablement symlink | Docker |
