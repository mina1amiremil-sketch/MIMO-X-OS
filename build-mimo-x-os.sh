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

# If running on an Ubuntu host (whose live-build defaults to Ubuntu mirrors and older suites),
# automatically execute inside a privileged Debian 12 (Bookworm) container when Docker is available.
if [[ ! -f /.dockerenv ]] && grep -qiE 'ubuntu|pop|mint' /etc/os-release 2>/dev/null && command -v docker >/dev/null 2>&1; then
  echo "==> Detected Ubuntu/derivative host; running inside native Debian 12 (bookworm) container..."
  exec docker run --rm --privileged \
    -v "$(pwd):/build" -w /build \
    debian:bookworm \
    bash -c "chmod +x build-mimo-x-os.sh && ./build-mimo-x-os.sh '$TARGET_ARCH'"
fi

echo "==> Installing Debian 12 live-build toolchain..."
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y \
  live-build debootstrap squashfs-tools xorriso syslinux-utils isolinux \
  debian-archive-keyring ca-certificates

if [[ "$TARGET_ARCH" == "i386" ]]; then
  KERNEL_FLAVOR="686-pae"
else
  KERNEL_FLAVOR="amd64"
fi

echo "==> Configuring live-build for Debian Bookworm ($TARGET_ARCH / $KERNEL_FLAVOR)..."
lb clean --purge || true

lb config noauto \
  --mode debian \
  --distribution bookworm \
  --parent-distribution bookworm \
  --architectures "$TARGET_ARCH" \
  --linux-flavours "$KERNEL_FLAVOR" \
  --binary-images iso-hybrid \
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
echo "==> Done! Bootable ISO ready: $ISO_OUT"
