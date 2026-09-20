# Installing Ubuntu Touch on the Samsung Galaxy A51

This installs an unofficial community port. It replaces Android entirely.

**Everything on the phone is erased.** Back up anything you care about first.

## What works

Display and touch, the Lomiri shell, launching apps, the on-screen keyboard,
Wi-Fi, USB networking, and Docker (preinstalled).

## What does not work

Telephony (calls, SMS, mobile data), Bluetooth, audio, GPS and the
fingerprint reader. If you need a phone, this is not one yet.

## Requirements

* **Samsung Galaxy A51, model SM-A515F.** The installer refuses to run on
  anything else. Other A51 variants (A515U, A515W and so on) are not
  supported.
* An **unlocked bootloader**. Unlocking wipes the device and permanently trips
  Knox: Samsung Pay, Secure Folder and some banking apps stop working forever,
  and that cannot be undone.
* **TWRP** for `a51`.
* About **7 GB free** on the data partition.
* A computer with `adb`, and `heimdall` or Odin.

## Step 1: unlock the bootloader

In Android: Settings > About phone > Software information, tap Build number
seven times, then Settings > Developer options > enable **OEM unlocking**.

Power off. Hold **Volume Up + Volume Down** and plug in the USB cable to enter
Download mode. Follow the on-screen prompt to unlock. The device reboots and
wipes itself.

## Step 2: install TWRP

Enter Download mode again: power off, hold **Volume Up + Volume Down**, plug
in the cable, then press **Volume Up** to continue.

With heimdall:

    heimdall flash --RECOVERY twrp-a51.img --no-reboot

One caveat that costs people a lot of time: **the device accepts exactly one
Odin session per entry into Download mode.** Any command, even a harmless
`heimdall print-pit`, uses it up, and everything after fails with
"Protocol initialisation failed". If that happens, re-enter Download mode and
run only the command you need.

After flashing, hold **Volume Up + Power** to boot straight into TWRP. Do not
let the device boot Android first - it would restore the stock recovery.

## Step 3: format the data partition

Ubuntu Touch needs an unencrypted **ext4** data partition. Android formats it
as f2fs and encrypts it, so this step is required.

In TWRP: **Wipe > Format Data**, type `yes`, confirm.

Then check the filesystem: **Wipe > Advanced Wipe > Data > Repair or Change
File System > Change File System > EXT4**.

This erases everything, including internal storage.

## Step 4: copy the package to the phone

Verify the download first:

    sha256sum -c SHA256SUMS

Then, with the phone in TWRP and connected:

    adb push ubuntu-touch-a51-YYYYMMDD.zip /sdcard/

The transfer takes a couple of minutes.

## Step 5: install

In TWRP: **Install**, select the zip, then **Swipe to confirm Flash**.

The installer checks the device model, the boot partition size, the
filesystem on the data partition and the free space before writing anything.
It then unpacks two disk images (about 7 GB in total, so allow several
minutes), writes the boot partition, reads it back and compares checksums.

Wait for:

    Done. Reboot into the system.

Then **Reboot System**.

## First boot

It takes roughly a minute. The screen shows the Ubuntu Touch logo, then the
lock screen. Swipe up to unlock.

**Do not press the power button while it boots.** A short press is read as a
shutdown request and the phone powers off.

## If something goes wrong

The installer stops with an explicit message and writes nothing further:

| Message | Meaning |
|---|---|
| `this package is for SM-A515F, the device reports ...` | wrong phone model |
| `boot partition is N bytes, expected ...` | not an A51, or the partition layout was changed |
| `wrong filesystem on /data` | repeat step 3 |
| `need about 7 GB free on /data` | free some space, or format the data partition |
| `boot partition does not match the image` | the write failed - do **not** reboot, try again |

The phone is not bricked in any of these cases: TWRP is still in the recovery
partition, reachable with **Volume Up + Power**.

## Going back to Android

Download the stock firmware for your CSC and flash all four parts (BL, AP, CP,
CSC) with Odin or heimdall. Use the `CSC` file rather than `HOME_CSC` so the
data partition is reformatted.

Knox stays tripped. That is irreversible.

## Notes for people who will tinker

* The root filesystem is mounted read-write, so `sudo apt install` works with
  no preparation.
* Anything installed with apt lives inside `rootfs.img` and is lost when the
  image is replaced by a later release.
* Docker keeps its images and containers on the data partition, not in the
  root image, so they survive a reinstall.
* ssh is not enabled by this image. Ubuntu Touch turns it on through the
  `persist.service.ssh` property, which is stored on the data partition.

## Untested

This port was developed on a device that had previously had `multidisabler`
applied, which zeroes several files under `/vendor` and disables dm-verity and
forced encryption. Installing on a device that has never been through that is
**untested**: it may need the same treatment first, or it may not. If you try
it, the outcome is worth reporting.
