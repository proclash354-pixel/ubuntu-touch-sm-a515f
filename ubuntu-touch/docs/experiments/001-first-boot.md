# 001 - first boot: the kernel works, the initramfs does not

Date: 2026-09-19. Device: SM-A515F, serial R58N75ADBBE.

## Question

Does our boot image (our kernel plus the `dynparts` halium-initramfs) boot?

## Result

It does not: the splash screen freezes and the device resets after about 100
seconds, in a loop. **The kernel itself is fine**, shown by the separating
experiment below.

## Findings along the way

### S-Boot falls into Download mode when the device tree fails

Writing the TWRP image into the `boot` partition produced:

```
couldn't find gpa0 symbol
failed to perform fixups in overlay
ufdt overlay apply fail
could not do Normal boot (DT_LOAD fail)
error verifying vbmeta image OK_NOT_SIGNED
```

* On a **normal** boot S-Boot applies the overlay from the `dtbo` partition to
  the DTB in the boot image. On a **recovery** boot it uses the
  `recovery_dtbo` embedded in the image instead.
* The TWRP image carries a `recovery_dtbo` (476 800 bytes). S-Boot on the
  normal path appears to compute the DTB offset as
  `header + kernel + ramdisk + second`, ignoring that section, and reads the
  wrong bytes.
* **Verified:** a TWRP image repacked *without* the `recovery_dtbo` section
  boots from the `boot` partition without a single complaint.
* Missing symbols were a false lead: all 420 symbols of our DTB cover the
  requirements of all four overlays in the `dtbo` partition. Checked by
  comparing the overlays' `__fixups__` against the base DTB's `__symbols__`.

`OK_NOT_SIGNED` for vbmeta is not an error; it is the normal state of an
unlocked bootloader.

**Useful consequence:** on `DT_LOAD fail` the device enters Download mode by
itself, with no button timing needed.

### S-Boot ignores the bootloader control block

Writing a `bootloader_message` with `command = "boot-recovery"` into the
`misc` partition - the standard way to ask for recovery - had no effect. The
A50 port reports the same.

### Separating experiment: our kernel with the TWRP ramdisk

A boot image of our kernel, the TWRP ramdisk and our `dt_table` **booted into
TWRP**:

```
Linux version 4.14.150-Grass@9850a8e91d #1 SMP PREEMPT Sat Sep 19 19:23:22 2026
```

That also turned three assumptions into facts:

| Claim | Check on the live device |
|---|---|
| `CONFIG_CMDLINE` + `CMDLINE_EXTEND` works | `/proc/cmdline` contains `console=tty0` and `loop.max_part=7`, appended to S-Boot's string |
| `CONFIG_VT=y` | `/sys/class/tty/tty0` exists |
| `CONFIG_SYSVIPC=y` | `/proc/sysvipc` exists |
| patch `0001-binderfs` | `/dev/binderfs` holds `binder`, `binder-control`, `hwbinder`, `vndbinder` |

This closes the main open question: the workaround for S-Boot ignoring the
header cmdline does work.

## Conclusion

The kernel is built correctly and runs. The halium-initramfs does not.

## Working hypothesis

`/data` is empty, so there is no `rootfs.img`. On failure `scripts/halium`
calls `halium_panic` -> `panic` -> the `scripts/panic/telnet` handler, which
brings up USB networking and waits. The Sailfish port for this same device
recorded that the USB gadget does not come up here at all ("the gadget panics
this kernel") and had to patch init so it would not reboot when the debug
channel fails to start.

The symptom matches: a hang, then a watchdog reset
(`softdog.soft_margin=100` in the bootloader's command line).

Nothing appears on screen because `CONFIG_FRAMEBUFFER_CONSOLE` is deliberately
off, so nothing draws kernel messages on the panel.

**Not yet confirmed.** Confirmation would come from reading
`/sys/fs/pstore/console-ramoops-0` right after a failed boot - see 002.

## The test loop in use

* The `boot` partition holds the repacked TWRP (no `recovery_dtbo`), which
  gives adb; `adb reboot download` reaches Download mode without buttons.
* Test images are written with `halium/scripts/device/flash-boot.sh`,
  which reads the partition back and verifies sha256.
* If a test image hangs, the only way back is Download mode by buttons.

## Aside: flashing over the Odin protocol

* **heimdall 2.0.2 works.** The failures were not a version problem: there is
  exactly **one Odin session per entry into Download mode**. Any command,
  including a harmless `print-pit`, consumes it, and everything after answers
  `Protocol initialisation failed` or times out. The command you want must be
  the first and only one.
* Thor 1.1.0 connects and opens a session, but `flashTar` times out on this
  device. Not needed in the end.
* `cdc_acm` and ModemManager were irrelevant - checked with the module
  unloaded and the service stopped.
