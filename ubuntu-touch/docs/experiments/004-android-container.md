# 004 - the Android container comes up

Date: 2026-09-19. Follows [003](003-first-successful-boot.md).

## Result

```
Finished mount-android-partitions.service - Mount Android partitions
Started lxc-android-config.service - LXC Android Config and Container Initialization
Started lightdm.service - Light Display Manager
```

The container runs. The proof is not from the systemd journal but from Android
itself - its HAL logs appear in `pmsg`:

```
ExynosCameraInterface DEBUG(HAL_getNumberOfCameras): Number of cameras(5)
ExynosCameraSensorInfo [CAM_ID(0)]: sensorId 120 name IMX582
SecCameraUtil, ExynosCameraMetadataConverter, crash_dump64, tombstoned
```

The camera HAL lives in `/vendor`, so `/vendor` is mounted and libhybris loads
from it. `nfcd` talks to `android.hardware.nfc` over gbinder; `ofonod`,
`repowerd` and `lightdm` follow.

Still missing: telephony (`Can't connect to RILD`) and Bluetooth (`CONFIG_BT`
was deliberately left off). The screen is still on the splash.

## The chain of causes

One symptom - `mount-android-partitions` failing with `ln: Already exists` -
had four nested causes. The first two attempts fixed consequences.

### 1. The Android image was not where the initramfs looks for it

The decisive evidence is the initramfs trace:

```
+ file_layout=halium
+ ANDROID_IMAGE_MODE=rootfs
+ mount -o loop,rw /tmpmnt/android-rootfs.img /android-rootfs
mount: mounting /tmpmnt/android-rootfs.img on /android-rootfs failed: No such file or directory
+ WARNING: Failed to mount Android system.img.
```

`identify_file_layout` picks the layout from what is on the data partition: if
`rootfs.img` is there, `file_layout=halium`, which means "both images sit side
by side on /data". Meanwhile `identify_android_image` recognises the image
**inside** `rootfs.img`, so the mode is right but the mount path is not. That
is an inconsistency inside the initramfs itself.

The GSI build ships `android-rootfs.img` inside the archive at
`var/lib/lxc/android/android-rootfs.img`, and our `build-rootfs-image.sh` puts
it there. For this initramfs it also has to be on `/data`.

**Consequence:** the installer must place both `rootfs.img` and
`android-rootfs.img` on `/data`.

### 2. The vendor fstab is empty - multidisabler zeroed it

```
cat: can't open '/root/var/lib/lxc/android/rootfs/fstab*': No such file or directory
```

The initramfs reads the Android `fstab` from the root of the Android image to
learn what to mount. The Halium GSI is generic and carries none.

The stock one cannot be used either: **`/vendor/etc/fstab.exynos9611` is 0
bytes on this device**, truncated by `multidisabler` when it disabled
dm-verity and forced encryption. `device-facts.md` recorded that 4 of 1303
files were modified, but not *what* was done to them - and that cost a
separate round.

Our own fstab: `halium/device/samsung-a51/fstab.exynos9611`.

### 3. The Halium script cannot resolve /dev/mapper devices

`process_single_fstab_entry` resolves a device like this:

```sh
label=$(echo $1 | awk -F/ '{print $NF}')
path="/dev/$label"
for dir in by-partlabel by-name by-label by-path by-uuid by-partuuid by-id; do ...
```

That is, by the **last component** of the first field, and only under `/dev/`
and `/dev/disk/*`. Logical partitions from `super` appear as `/dev/mapper/*`
and are not found by direct path.

What saves it is that their filesystem labels match the names, verified on the
device:

```
tune2fs -l /dev/block/mapper/vendor -> Filesystem volume name: vendor
                             odm    -> odm
                             product -> product
```

So they resolve through `/dev/disk/by-label/`, and the first field of our
fstab is written so that its basename equals the label.

### 4. The Android image is full

Adding the fstab failed at first:

```
cat: xwrite: No space left on device
```

`android-rootfs.img` from the GSI build is 430 047 232 bytes with 104 961 of
104 992 blocks used.

Growing it with `truncate` + `resize2fs` worked for blocks but not for inodes,
which caused a separate failure later - see
[005](005-usb-gadget-reboot-loop.md). The image is now rebuilt from scratch by
`scripts/release/make-android-rootfs.sh`.

## How this was untangled

`set -x` tracing into `pmsg`, first for the initramfs and then for
`mount-android-partitions`. Two ways to lose that trace:

* **Ubuntu Touch takes pstore for itself.** `systemd-pstore.service` moves
  `/sys/fs/pstore` into `/var/lib/systemd/pstore` at boot and clears it. It is
  masked in the devel image.
* **TWRP also writes to pmsg.** After returning to recovery, read the trace
  first or TWRP's own logs will push it out.
