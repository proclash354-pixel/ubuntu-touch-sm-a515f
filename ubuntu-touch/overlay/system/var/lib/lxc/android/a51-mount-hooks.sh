# See ubuntu-touch/docs/system-tweaks.md in the source repository

A51_HOOKS=/var/lib/lxc/android

if [ -f "$A51_HOOKS/usb.rc.empty" ]; then
    mount --bind "$A51_HOOKS/usb.rc.empty" \
        "${LXC_ROOTFS_MOUNT}/vendor/etc/init/init.exynos9611.usb.rc" \
        || echo "a51-mount-hooks: failed to override init.exynos9611.usb.rc" >&2
fi

if [ -f "$A51_HOOKS/empty-manifest.xml" ]; then
    mount --bind "$A51_HOOKS/empty-manifest.xml" \
        "${LXC_ROOTFS_MOUNT}/vendor/etc/vintf/manifest/vaultkeeper_manifest.xml" \
        || echo "a51-mount-hooks: failed to override vaultkeeper_manifest.xml" >&2
fi
