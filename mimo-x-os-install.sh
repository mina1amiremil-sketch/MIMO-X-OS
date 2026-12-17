#!/usr/bin/env bash
# ==============================================================================
# /usr/local/bin/mimo-x-install — Hard Drive / SSD Installer
# Supports both interactive terminal prompts and GUI automation flags:
#   --disk /dev/sda --user mimo --password secret --hostname mimo-pc --yes
# ==============================================================================
set -euo pipefail

if [[ "$(id -u)" -ne 0 ]]; then
  echo "Please run as root: sudo mimo-x-install"
  exit 1
fi

TARGET_DISK=""
NEW_USER="mimo-x"
NEW_PASS=""
TARGET_HOSTNAME="mimo-x"
AUTO_YES="0"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --disk)
      TARGET_DISK="${2:-}"
      shift 2
      ;;
    --user)
      NEW_USER="${2:-mimo-x}"
      shift 2
      ;;
    --password)
      NEW_PASS="${2:-}"
      shift 2
      ;;
    --hostname)
      TARGET_HOSTNAME="${2:-mimo-x}"
      shift 2
      ;;
    --yes|-y)
      AUTO_YES="1"
      shift
      ;;
    *)
      shift
      ;;
  esac
done

MNT="/mnt/mimox-target"
cleanup_target() {
  set +e
  for dir in dev/pts dev proc sys run; do
    mountpoint -q "${MNT}/${dir}" && umount -l "${MNT}/${dir}"
  done
  mountpoint -q "${MNT}/boot/efi" && umount "${MNT}/boot/efi"
  mountpoint -q "${MNT}" && umount "${MNT}"
}
trap cleanup_target EXIT

if [[ -z "${TARGET_DISK}" ]]; then
  echo "============================================================"
  echo "  MIMO-X OS Hard Drive / SSD Setup"
  echo "  Account: mimo-x | Hostname: mimo-x"
  echo "============================================================"
  echo ""
  lsblk -d -o NAME,SIZE,MODEL,TRAN
  echo ""
  read -rp "Enter target disk (e.g. /dev/sda or /dev/nvme0n1): " TARGET_DISK
  read -rp "Custom username [${NEW_USER}]: " INPUT_USER
  NEW_USER="${INPUT_USER:-${NEW_USER}}"
  read -rsp "Create sign-in password for ${NEW_USER} (leave blank for auto sign-in): " NEW_PASS
  echo ""
fi

if [[ ! -b "${TARGET_DISK}" ]]; then
  echo "Error: '${TARGET_DISK}' is not a valid block device." >&2
  exit 1
fi

if [[ "${AUTO_YES}" != "1" ]]; then
  read -rp "WARNING: ALL DATA ON ${TARGET_DISK} WILL BE ERASED. Type YES to continue: " CONFIRM
  if [[ "${CONFIRM}" != "YES" ]]; then
    echo "Installation cancelled."
    exit 0
  fi
fi

NEW_USER="$(echo "${NEW_USER}" | tr '[:upper:]' '[:lower:]' | tr -cd 'a-z0-9_-')"
[[ -z "${NEW_USER}" ]] && NEW_USER="mimo-x"
TARGET_HOSTNAME="$(echo "${TARGET_HOSTNAME}" | tr '[:upper:]' '[:lower:]' | tr -cd 'a-z0-9-')"
[[ -z "${TARGET_HOSTNAME}" ]] && TARGET_HOSTNAME="mimo-x"

PART_PREFIX="${TARGET_DISK}"
if [[ "${TARGET_DISK}" == *nvme* || "${TARGET_DISK}" == *mmcblk* ]]; then
  PART_PREFIX="${TARGET_DISK}p"
fi

echo "Partitioning ${TARGET_DISK} (GPT + BIOS Boot + EFI + Root)..."
wipefs -af "${TARGET_DISK}"
parted -s "${TARGET_DISK}" mklabel gpt
parted -s "${TARGET_DISK}" mkpart bios_grub 1MiB 3MiB
parted -s "${TARGET_DISK}" set 1 bios_grub on
parted -s "${TARGET_DISK}" mkpart ESP fat32 3MiB 515MiB
parted -s "${TARGET_DISK}" set 2 esp on
parted -s "${TARGET_DISK}" mkpart primary ext4 515MiB 100%

partprobe "${TARGET_DISK}" || true
sleep 1

mkfs.vfat -F32 "${PART_PREFIX}2"
mkfs.ext4 -F -L "MIMO_X_OS_ROOT" "${PART_PREFIX}3"

echo "Mounting target partitions..."
mkdir -p "${MNT}"
mount "${PART_PREFIX}3" "${MNT}"
mkdir -p "${MNT}/boot/efi"
mount "${PART_PREFIX}2" "${MNT}/boot/efi"

ARCH_SUBDIR="live-x32"
if [[ "$(uname -m)" == "x86_64" ]]; then
  ARCH_SUBDIR="live-x64"
fi

SQUASH_IMG=""
for candidate in   "/run/live/medium/${ARCH_SUBDIR}/filesystem.squashfs"   "/lib/live/mount/medium/${ARCH_SUBDIR}/filesystem.squashfs"   "/run/live/medium/live/filesystem.squashfs"; do
  if [[ -f "${candidate}" ]]; then
    SQUASH_IMG="${candidate}"
    break
  fi
done

if [[ -z "${SQUASH_IMG}" ]]; then
  echo "Error: Could not find live SquashFS filesystem image." >&2
  exit 1
fi

echo "Installing MIMO-X OS system image to ${TARGET_DISK}..."
unsquashfs -f -d "${MNT}" "${SQUASH_IMG}"

echo "Configuring account, hostname, fstab, and GRUB bootloader..."
echo "${TARGET_HOSTNAME}" > "${MNT}/etc/hostname"
cat > "${MNT}/etc/hosts" <<EOF
127.0.0.1 localhost
127.0.1.1 ${TARGET_HOSTNAME}
EOF

if ! chroot "${MNT}" id "${NEW_USER}" >/dev/null 2>&1; then
  chroot "${MNT}" useradd -m -s /bin/bash -G sudo,video,audio,input,netdev "${NEW_USER}"
fi

if [[ -n "${NEW_PASS}" ]]; then
  echo "${NEW_USER}:${NEW_PASS}" | chroot "${MNT}" chpasswd
  cat > "${MNT}/etc/lightdm/lightdm.conf.d/50-mimox.conf" <<EOF
[Seat:*]
user-session=openbox
EOF
else
  cat > "${MNT}/etc/lightdm/lightdm.conf.d/50-mimox.conf" <<EOF
[Seat:*]
autologin-user=${NEW_USER}
autologin-user-timeout=0
user-session=openbox
EOF
fi

mkdir -p "${MNT}/home/${NEW_USER}/.config/mimox-os" "${MNT}/home/${NEW_USER}/Desktop" "${MNT}/home/${NEW_USER}/Documents" "${MNT}/home/${NEW_USER}/Downloads" "${MNT}/home/${NEW_USER}/Pictures" "${MNT}/home/${NEW_USER}/Games"
if [[ -f "/home/mimo-x/.config/mimox-os/user-state.json" ]]; then
  cp "/home/mimo-x/.config/mimox-os/user-state.json" "${MNT}/home/${NEW_USER}/.config/mimox-os/user-state.json" || true
fi
chroot "${MNT}" chown -R "${NEW_USER}:${NEW_USER}" "/home/${NEW_USER}"

ROOT_UUID="$(blkid -s UUID -o value "${PART_PREFIX}3")"
EFI_UUID="$(blkid -s UUID -o value "${PART_PREFIX}2")"

cat > "${MNT}/etc/fstab" <<EOF
UUID=${ROOT_UUID}  /          ext4  defaults,noatime  0 1
UUID=${EFI_UUID}   /boot/efi  vfat  umask=0077        0 2
EOF

for dir in dev dev/pts proc sys run; do
  mkdir -p "${MNT}/${dir}"
  mount --bind "/${dir}" "${MNT}/${dir}"
done

if [[ -d /sys/firmware/efi ]]; then
  EFI_TARGET="i386-efi"
  if [[ "$(uname -m)" == "x86_64" ]]; then
    EFI_TARGET="x86_64-efi"
  fi
  chroot "${MNT}" grub-install --target="${EFI_TARGET}" --efi-directory=/boot/efi --bootloader-id="MIMO-X OS" --recheck || true
fi
chroot "${MNT}" grub-install --target=i386-pc "${TARGET_DISK}" || true
chroot "${MNT}" update-grub

echo "MIMO-X OS installed cleanly on ${TARGET_DISK}. Remove the USB/ISO and reboot!"
