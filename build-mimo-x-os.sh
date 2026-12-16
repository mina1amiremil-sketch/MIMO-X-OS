#!/usr/bin/env bash
set -euo pipefail

# MIMO-X OS (MIMOWS) — Real Linux live-build ISO Compiler
# Usage: sudo ./build-mimo-x-os.sh [amd64|i386]

TARGET_ARCH="${1:-amd64}"
ISO_OUT="MIMO-X OS.iso"

if [[ $EUID -ne 0 ]]; then
  echo "Please run as root: sudo ./build-mimo-x-os.sh $TARGET_ARCH"
  exit 1
fi

# On Ubuntu or derivative hosts, bootstrap a clean Debian 12 (Bookworm) builder chroot
# directly from deb.debian.org (avoids Ubuntu's old live-build and avoids Docker Hub).
if [[ "${IN_DEBIAN_CHROOT:-0}" != "1" ]] && ! grep -qE '^VERSION_CODENAME=bookworm|^VERSION_CODENAME=trixie' /etc/os-release 2>/dev/null; then
  echo "==> Bootstrapping native Debian 12 (bookworm) builder chroot (no Docker Hub needed)..."
  export DEBIAN_FRONTEND=noninteractive
  apt-get update
  apt-get install -y --no-install-recommends debootstrap debian-archive-keyring ca-certificates

  CHROOT_DIR="/tmp/mimo-debian-bookworm"
  rm -rf "$CHROOT_DIR"
  debootstrap --include=ca-certificates,debian-archive-keyring bookworm "$CHROOT_DIR" http://deb.debian.org/debian/

  cp /etc/resolv.conf "$CHROOT_DIR/etc/resolv.conf"
  mkdir -p "$CHROOT_DIR/build" "$CHROOT_DIR/dev/pts" "$CHROOT_DIR/dev/shm" "$CHROOT_DIR/proc" "$CHROOT_DIR/sys"

  cleanup_chroot() {
    umount -lf "$CHROOT_DIR/build" 2>/dev/null || true
    umount -lf "$CHROOT_DIR/dev/shm" 2>/dev/null || true
    umount -lf "$CHROOT_DIR/dev/pts" 2>/dev/null || true
    umount -lf "$CHROOT_DIR/dev" 2>/dev/null || true
    umount -lf "$CHROOT_DIR/sys" 2>/dev/null || true
    umount -lf "$CHROOT_DIR/proc" 2>/dev/null || true
    rm -rf "$CHROOT_DIR" 2>/dev/null || true
  }
  trap cleanup_chroot EXIT

  mount --bind /dev "$CHROOT_DIR/dev"
  mount --bind /dev/pts "$CHROOT_DIR/dev/pts"
  mount -t tmpfs tmpfs "$CHROOT_DIR/dev/shm"
  mount -t proc proc "$CHROOT_DIR/proc"
  mount -t sysfs sysfs "$CHROOT_DIR/sys"
  mount --bind "$(pwd)" "$CHROOT_DIR/build"

  echo "==> Entering Debian 12 builder chroot..."
  chroot "$CHROOT_DIR" /usr/bin/env -i \
    HOME=/root \
    PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    TERM="${TERM:-xterm}" \
    IN_DEBIAN_CHROOT=1 \
    DEBIAN_FRONTEND=noninteractive \
    /bin/bash -c "cd /build && chmod +x build-mimo-x-os.sh && ./build-mimo-x-os.sh '$TARGET_ARCH'"
  exit 0
fi

echo "==> Installing Debian 12 live-build toolchain..."
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y --no-install-recommends \
  live-build debootstrap squashfs-tools xorriso syslinux-utils isolinux \
  debian-archive-keyring ca-certificates

if [[ "$TARGET_ARCH" == "i386" ]]; then
  KERNEL_FLAVOR="686-pae"
else
  KERNEL_FLAVOR="amd64"
fi

echo "==> Configuring live-build for Debian Bookworm ($TARGET_ARCH / $KERNEL_FLAVOR) with XZ compression..."
lb clean --purge || true

lb config noauto \
  --mode debian \
  --distribution bookworm \
  --parent-distribution bookworm \
  --architectures "$TARGET_ARCH" \
  --linux-flavours "$KERNEL_FLAVOR" \
  --binary-images iso-hybrid \
  --apt-recommends false \
  --compression xz \
  --archive-areas "main contrib non-free non-free-firmware" \
  --mirror-bootstrap "http://deb.debian.org/debian/" \
  --mirror-chroot "http://deb.debian.org/debian/" \
  --mirror-chroot-security "http://security.debian.org/debian-security/" \
  --mirror-binary "http://deb.debian.org/debian/" \
  --mirror-binary-security "http://security.debian.org/debian-security/" \
  --bootappend-live "boot=live components locales=en_US.UTF-8 keyboard-layouts=us,ara keyboard-options=grp:alt_shift_toggle username=mimows quiet splash" \
  --iso-application "MIMO-X OS" \
  --iso-publisher "MIMOWS" \
  --iso-volume "MIMO_X_OS" \
  --debian-installer none \
  --memtest none \
  --zsync false

echo "==> Ensuring executable permissions..."
chmod +x auto/config config/hooks/live/*.hook.chroot config/includes.chroot/usr/local/bin/mimo-* 2>/dev/null || true

echo "==> Building MIMO-X OS ISO..."
lb build

BUILT_ISO=$(ls -1 live-image-*.hybrid.iso 2>/dev/null | head -n 1 || true)
if [[ -z "$BUILT_ISO" ]]; then
  echo "ERROR: ISO image was not produced. Check binary.log for details."
  exit 1
fi

mv -f "$BUILT_ISO" "$ISO_OUT"
sha256sum "$ISO_OUT" > "${ISO_OUT}.sha256"
ls -lh "$ISO_OUT"
echo "==> Done! Bootable ISO ready: $ISO_OUT"
