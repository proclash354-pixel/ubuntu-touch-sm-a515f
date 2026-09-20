# Ubuntu Touch on the Samsung Galaxy A51 (SM-A515F) with pre-installed Docker

An unofficial port of Ubuntu Touch to the Galaxy A51 (`a51`, Exynos 9611),
built on Halium 13 against the stock Android 13 vendor partition
(`A515FXXU8HWI1`) - the only vendor this bootloader accepts, since it is fused
to revision 8 and Samsung blocks the downgrade.

Working: display and touch, the Lomiri shell, apps, the on-screen keyboard,
Wi-Fi, USB networking, Docker.
Not working: telephony, Bluetooth, audio, GPS, fingerprint.

## Layout

| | |
|---|---|
| [`halium/`](halium/) | Device base: kernel pin, patches, Kconfig fragments, boot image tooling, and the facts measured on this device. |
| [`ubuntu-touch/`](ubuntu-touch/) | The port: `deviceinfo`, the system overlay, release scripts and the TWRP-flashable installer. |

## Where to start

* Installing: [`ubuntu-touch/docs/install.md`](ubuntu-touch/docs/install.md)
* Building: [`halium/docs/build-environment.md`](halium/docs/build-environment.md)
* What this device is: [`halium/device/samsung-a51/device-facts.md`](halium/device/samsung-a51/device-facts.md)
* Why a workaround exists: [`ubuntu-touch/docs/system-tweaks.md`](ubuntu-touch/docs/system-tweaks.md)
* Building the release package: `ubuntu-touch/scripts/ci/build-release.sh`,
  described in [`ubuntu-touch/docs/ci.md`](ubuntu-touch/docs/ci.md)
