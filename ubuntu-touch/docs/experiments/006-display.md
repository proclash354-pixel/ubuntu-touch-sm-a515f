# 006 - display: a four-byte empty XML file that removed all graphics

Date: 2026-09-20. Outcome: Ubuntu Touch boots into the shell, 1080x2400.

## Starting point

The compositor crashed in a loop and lightdm restarted it forever:

    mirserver: Found graphics driver: ubports:android2 (version 1.8.0) Support priority: 0
    ERROR: Exception while creating graphics platform
    ERROR: Failed to find platform for current system

## Step 1. Graphics probe: 0 -> 272

`probe_graphics_platform` in graphics-android2 reads the Android property
`ro.build.version.sdk` and requires > 25. Properties could not be read because
`libselinux_stubs.so` had been preloaded **globally** through
`init.environ.rc`: that fixes HALs aborting in `registerAsService` but breaks
the property service.

The fix is to narrow it: `setenv LD_PRELOAD libselinux_stubs.so` in
`servicemanager.rc` and `hwservicemanager.rc` only, which is how the A50 port
does it. Now handled by `scripts/release/make-android-rootfs.sh`.

After that: `Support priority: 272`, `Selected driver: ubports:android2`.

## Step 2. `gralloc-mapper is missing`

The next crash. The string belongs to `GraphicBufferMapper` in
`/android/system/lib64/libui.so` (`LOG_ALWAYS_FATAL`, hence SIGABRT): it tries
Gralloc4 -> Gralloc3 -> Gralloc2 and kills the process if no mapper loads.

What was checked and found **healthy** - worth listing, because it took time:

* `/dev/binder`, `/dev/hwbinder` and `/dev/vndbinder` exist and are 0666;
* the vendor ships `android.hardware.graphics.mapper@2.0-impl-2.1.so` and it
  loads: `android_dlopen()` through libhybris opens it and
  `HIDL_FETCH_IMapper("default")` returns a valid object;
* `hwcomposer.exynos9611.so` loads and `FBIOGET_VSCREENINFO` answers;
* `/vendor/etc/vintf/manifest.xml` was restored and declares the mapper:
  `<transport arch="32+64">passthrough</transport>`, `<version>2.1</version>`.

The decisive evidence was an strace of the compositor:

    openat("/dev/__properties__/u:object_r:hwservicemanager_prop:s0") = 24
    openat("/dev/hwbinder", O_RDWR|O_CLOEXEC) = 24
    ioctl(24, BINDER_VERSION) = 0
    ioctl(24, BINDER_WRITE_READ) = 0      x3
    --- SIGABRT ---

Not a single attempt to open `mapper@2.0-impl*.so`. So the passthrough branch
was never tried: `getRawServiceInternal()` asks hwservicemanager for the
transport (libhidlbase does not link libvintf - checked in its dependencies -
so this is IPC, not a local manifest read) and returns nullptr on an EMPTY
answer, never reaching the dlopen.

## Step 3. Why hwservicemanager answered EMPTY

A second strace, this time of hwservicemanager by its host pid while the
compositor started, showed it re-reading the whole manifest including every
fragment in `/vendor/etc/vintf/manifest/`. So the files are being reached.

The hint was elsewhere: the only services registered with it were framework
ones (`android.hidl.allocator@1.0`, `android.hidl.manager@1.0`,
`android.system.suspend@1.0`) and not a single vendor one. And logcat carried

    E HidlServiceManagement: Service android.hardware.wifi@1.6::IWifi/default
      must be in VINTF manifest in order to register/get.

so the refusal was not about the mapper but about everything from the vendor.

The cause:

    $ find /vendor/etc/vintf -size 0 -type f
    /vendor/etc/vintf/manifest/vaultkeeper_manifest.xml

**A zero-length file.** libvintf cannot parse empty XML, and a failure in
**any** fragment makes `VintfObject::GetDeviceHalManifest()` return nullptr for
the whole manifest - not "the manifest without that piece" but "no manifest".
`getTransport()` then answers EMPTY for every vendor HAL.

This is multidisabler's doing: it truncates files instead of deleting them.
The same happened to `fstab.exynos9611`, `fstab.ramplus`, `fs_config_files`
and `fs_config_dirs`, which were fixed earlier - this one was missed because
it broke nothing *visibly*.

Fixed by binding a well-formed empty manifest over it:

    <manifest version="1.0" type="device"/>

`/vendor` is read-only inside super, so the bind happens in the container's
mount namespace - `overlay/system/var/lib/lxc/android/a51-mount-hooks.sh`.

## Step 4. `buffer allocation failed` in the greeter

The compositor came up and reported

    * Output 1: LVDS connected, used
      |_ Preferred mode 1080x2400

but the greeter (uid 108, lightdm) crashed in a loop with
`buffer allocation failed`.

This kernel is 4.14, which predates dma-buf heaps, so legacy ION (`/dev/ion`)
is the only buffer allocator Mali's gralloc has - and the node is created
`0600 root:root`. The compositor runs as root and allocates; the greeter does
not.

Fixed with a udev rule,
`overlay/system/usr/lib/udev/rules.d/99-a51-graphics.rules`. The A50 port
records the same conclusion.

## Method notes

1. The symptom named the wrong layer. `gralloc-mapper is missing` was about
   XML parsing in the vendor manifest, and `buffer allocation failed` was
   about permissions on a device node. Neither was about graphics.
2. A truncated file is not the same as a missing one. libvintf skips a missing
   fragment and fails on an empty one. `find /vendor -size 0 -type f` is worth
   running on any device that has been through multidisabler.
3. strace was the most informative tool: first on the client, showing the
   dlopen was never attempted, then on hwservicemanager by host pid, showing
   it does read the files - so the problem was their content.
4. "Only framework services registered, no vendor ones" points straight at the
   device manifest rather than at any individual HAL. That check should come
   before digging into a single HAL.
