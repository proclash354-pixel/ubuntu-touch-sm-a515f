# CI

`.github/workflows/build.yml`, at the root of the repository, builds the
flashable zip from scratch and publishes it. Nothing in the build needs the device, a proprietary blob or a
secret: the kernel comes from the pin in `halium/kernel/source.lock`, the
Android system from the Halium GSI pinned in `gsi.lock`, and the Ubuntu Touch
rootfs from the UBports image server. The vendor partition stays on the phone
and is never part of an image.

## What it does

1. Checks out the repository.
2. Frees ~25 GB on the runner and installs the host packages from
   `halium/docs/build-environment.md`.
3. Runs `scripts/ci/build-release.sh`, which is the same script to use locally.
4. Uploads `ubuntu-touch-a51-<date>.zip`, `SHA256SUMS` and `INSTALL.md` as a
   build artifact, and on a tag also publishes them as a release.

## Triggers

* A tag starting with `v` - builds and publishes a release.
* Manual (`workflow_dispatch`), with one optional input: a Halium GSI build
  number that overrides the pin in `gsi.lock`.

There is no build on every push. A run takes most of an hour and produces 8 GB
of images; a tag or a manual run is the honest granularity.

## Before the first run

Push the repository to GitHub. Nothing else is needed: no secrets, no
settings, no second checkout - the release step uses the token GitHub hands
the job.

## Running the same build locally

    scripts/ci/build-release.sh

It expects the build container mounted at `/mnt/a51-build`, needs passwordless
sudo for the loop mounts, and writes `out/release-<date>/` with the three
images, the zip, `INSTALL.md` and `SHA256SUMS`. Override the paths with
`A51_BUILD_DIR`, `A51_OUT_DIR`, `A51_CACHE_DIR`, `A51_PORT_DIR` and
`A51_RELEASE_DIR`.

Set `A51_NO_BUILD_CONTAINER=1` to build outside the ext4 container, which is
what CI does. The container exists because this project lives on NTFS; a runner
has a normal filesystem and does not need it. The path must still contain no
space and no colon - kbuild refuses those.

## Runner requirements

A GitHub-hosted `ubuntu-24.04` runner is enough, but only just: the kernel
object tree alone is ~13 GB, the images add ~8 GB, and the job builds on `/mnt`
for that reason. The job frees the preinstalled Android SDK, .NET and GHC
before it starts. A self-hosted runner with 60 GB of disk needs none of that
and reuses its caches between runs.

The toolchains and the GSI tarball are cached; the Ubuntu Touch rootfs is not,
because the `daily` channel publishes a new one every day. `out/rootfs-source.txt`
inside every build records exactly which rootfs was used.

## What is not verified

The workflow has never run: this port was built by hand, and the repository
has no remote yet. What is verified is that `scripts/build.sh`
works outside the build container with `A51_NO_BUILD_CONTAINER=1` - it clones
the pinned kernel tree, applies all three patches and installs the config
fragments - and that every step after it is the same code that produced the
current release. Expect to fix small things in the first run, most likely disk
space on the hosted runner.
