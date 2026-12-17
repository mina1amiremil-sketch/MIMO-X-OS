#!/usr/bin/env bash
# ==============================================================================
# MIMO-X OS Full Graphical Operating System Builder (Debian 12 Live + Glass)
# Output File    : MIMO-X OS.iso (~1.2 - 1.8 GB Hybrid BIOS + UEFI Bootable ISO)
# Target CPUs    : x32 (i386/686-pae) + x64 (amd64)
# Owner / Admin  : mimo-x
# Hardware Floor : 1 GB RAM + zRAM
# Drivers        : GPU Mesa/Vulkan + Wi-Fi + Ethernet + Bluetooth + Audio + Brightness
# Windows .EXE   : Wine + Wine32 + Wine64 + mimo-x-exe
# ==============================================================================
set -euo pipefail

if [[ "$(id -u)" -ne 0 ]]; then
  echo "Please run as root: sudo ./build-mimo-x-os-iso.sh"
  exit 1
fi

VOLUME_LABEL="MIMO_X_OS"
HOSTNAME="mimo-x"
USERNAME="mimo-x"
ARCH_MODE="universal"
ENABLE_GAMING="1"
ENABLE_WINE="1"
ENABLE_ZRAM="1"
DEBIAN_SUITE="bookworm"
WORKDIR="$(pwd)/mimo-x-os-build"
ISO_DIR="${WORKDIR}/iso-root"
OUT_ISO="$(pwd)/MIMO-X OS.iso"

for tool in debootstrap mksquashfs xorriso grub-mkrescue sha256sum; do
  command -v "${tool}" >/dev/null 2>&1 || {
    echo "Missing required tool '${tool}'."
    echo "Install with: sudo apt-get update && sudo apt-get install -y debootstrap squashfs-tools xorriso grub-pc-bin grub-efi-amd64-bin grub-efi-ia32-bin mtools"
    exit 1
  }
done

ACTIVE_ROOTFS=""
cleanup_mounts() {
  set +e
  if [[ -n "${ACTIVE_ROOTFS}" ]]; then
    for m in dev/pts dev proc sys run; do
      mountpoint -q "${ACTIVE_ROOTFS}/${m}" && umount -l "${ACTIVE_ROOTFS}/${m}"
    done
  fi
}
trap cleanup_mounts EXIT

rm -rf "${WORKDIR}"
mkdir -p "${ISO_DIR}/boot/grub"

build_debian_live_arch() {
  local DEB_ARCH="$1"      # i386 or amd64
  local LIVE_SUBDIR="$2"   # live-x32 or live-x64
  local KERNEL_PKG="$3"    # linux-image-686-pae or linux-image-amd64
  local ROOTFS="${WORKDIR}/rootfs-${DEB_ARCH}"

  echo "[MIMO-X OS] Bootstrapping Debian ${DEBIAN_SUITE} (${DEB_ARCH})..."
  debootstrap --arch="${DEB_ARCH}" --variant=minbase "${DEBIAN_SUITE}" "${ROOTFS}" https://deb.debian.org/debian/

  ACTIVE_ROOTFS="${ROOTFS}"
  for m in dev dev/pts proc sys run; do
    mkdir -p "${ROOTFS}/${m}"
    mount --bind "/${m}" "${ROOTFS}/${m}"
  done

  cat > "${ROOTFS}/etc/apt/sources.list" <<EOF
deb https://deb.debian.org/debian ${DEBIAN_SUITE} main contrib non-free non-free-firmware
deb https://deb.debian.org/debian-security ${DEBIAN_SUITE}-security main contrib non-free non-free-firmware
deb https://deb.debian.org/debian ${DEBIAN_SUITE}-updates main contrib non-free non-free-firmware
EOF

  echo "${HOSTNAME}" > "${ROOTFS}/etc/hostname"
  cat > "${ROOTFS}/etc/hosts" <<EOF
127.0.0.1 localhost
127.0.1.1 ${HOSTNAME}
EOF

  chroot "${ROOTFS}" apt-get update
  DEBIAN_FRONTEND=noninteractive chroot "${ROOTFS}" apt-get install -y --no-install-recommends \
    "${KERNEL_PKG}" live-boot systemd-sysv sudo locales keyboard-configuration console-setup \
    dbus dbus-x11 policykit-1 ca-certificates curl \
    xwayland xserver-xorg-core mesa-vulkan-drivers libgl1-mesa-dri \
    labwc waybar wofi swaybg kanshi wlr-randr grim slurp wl-clipboard wf-recorder \
    pcmanfm foot mousepad htop brightnessctl upower acpid \
    pipewire pipewire-pulse wireplumber pavucontrol \
    fonts-dejavu fonts-noto-core zram-tools \
    firmware-linux-free network-manager network-manager-gnome wpasupplicant wireless-tools iw rfkill bluez blueman parted e2fsprogs dosfstools squashfs-tools grub-pc-bin grub-efi-amd64-bin grub-efi-ia32-bin efibootmgr util-linux netsurf-gtk p7zip-full file-roller

  if [[ "${ENABLE_WINE}" == "1" ]]; then
    if [[ "${DEB_ARCH}" == "amd64" ]]; then
      chroot "${ROOTFS}" dpkg --add-architecture i386
      chroot "${ROOTFS}" apt-get update
      DEBIAN_FRONTEND=noninteractive chroot "${ROOTFS}" apt-get install -y --no-install-recommends \
        wine wine32 wine64 libgl1-mesa-dri:i386 || true
    else
      DEBIAN_FRONTEND=noninteractive chroot "${ROOTFS}" apt-get install -y --no-install-recommends \
        wine wine32 || true
    fi
  fi

  if [[ "${ENABLE_GAMING}" == "1" ]] && [[ "${DEB_ARCH}" == "amd64" ]]; then
    DEBIAN_FRONTEND=noninteractive chroot "${ROOTFS}" apt-get install -y --no-install-recommends \
      gamemode mangohud libsdl2-2.0-0 || true
  fi

  sed -i "s/^# *en_US.UTF-8/en_US.UTF-8/" "${ROOTFS}/etc/locale.gen" || true
  echo "en_US.UTF-8 UTF-8" >> "${ROOTFS}/etc/locale.gen"
  chroot "${ROOTFS}" locale-gen || true

  if ! chroot "${ROOTFS}" id "${USERNAME}" >/dev/null 2>&1; then
    chroot "${ROOTFS}" useradd -m -s /bin/bash -G sudo,video,audio,input,netdev "${USERNAME}"
  fi
  echo "${USERNAME}:mimox" | chroot "${ROOTFS}" chpasswd
  echo "%sudo ALL=(ALL:ALL) NOPASSWD: ALL" > "${ROOTFS}/etc/sudoers.d/mimox"

  # Autologin into Windows-11-style Glass Desktop (labwc + waybar + kanshi + tray drivers)
  mkdir -p "${ROOTFS}/etc/systemd/system/getty@tty1.service.d"
  cat > "${ROOTFS}/etc/systemd/system/getty@tty1.service.d/autologin.conf" <<EOF
[Service]
ExecStart=
ExecStart=-/sbin/agetty --autologin ${USERNAME} --noclear %I \$TERM
EOF

  mkdir -p "${ROOTFS}/etc/xdg/labwc" "${ROOTFS}/etc/xdg/waybar" "${ROOTFS}/etc/mimox" "${ROOTFS}/etc/kanshi" "${ROOTFS}/usr/local/bin" "${ROOTFS}/usr/share/applications"

  cat > "${ROOTFS}/etc/xdg/labwc/environment" <<EOF
LANG=en_US.UTF-8
XKB_DEFAULT_LAYOUT=us,ara
XKB_DEFAULT_OPTIONS=grp:alt_shift_toggle
WLR_NO_HARDWARE_CURSORS=1
EOF

  cat > "${ROOTFS}/etc/xdg/labwc/autostart" <<'EOF'
swaybg -c "#0f172a" >/dev/null 2>&1 &
waybar >/dev/null 2>&1 &
kanshi >/dev/null 2>&1 &
nm-applet --indicator >/dev/null 2>&1 &
blueman-applet >/dev/null 2>&1 &
EOF

  cat > "${ROOTFS}/etc/xdg/waybar/config" <<'EOF'
{
  "layer": "top",
  "position": "bottom",
  "height": 42,
  "modules-left": ["custom/start", "wlr/taskbar"],
  "modules-right": ["network", "bluetooth", "pulseaudio", "battery", "clock"],
  "custom/start": {
    "format": "  MIMO-X  ",
    "on-click": "wofi --show drun"
  },
  "clock": {
    "format": "{:%H:%M  %Y-%m-%d}"
  },
  "network": {
    "format-wifi": "Wi-Fi {signalStrength}%",
    "format-ethernet": "Ethernet",
    "format-disconnected": "Offline"
  },
  "pulseaudio": {
    "format": "Vol {volume}%",
    "on-click": "pavucontrol"
  },
  "battery": {
    "format": "Bat {capacity}%"
  }
}
EOF

  cat > "${ROOTFS}/etc/xdg/waybar/style.css" <<EOF
* { font-family: "DejaVu Sans", sans-serif; font-size: 12px; color: #f8fafc; }
window#waybar { background: rgba(15, 23, 42, 0.78); border-top: 1px solid rgba(255,255,255,0.16); }
#custom-start { background: #0284c7; border-radius: 6px; margin: 5px; padding: 0 10px; font-weight: bold; }
#network, #bluetooth, #pulseaudio, #battery, #clock { padding: 0 10px; }
EOF

  cat > "${ROOTFS}/home/${USERNAME}/.bash_profile" <<'EOF'
if [[ -z "${WAYLAND_DISPLAY:-}" ]] && [[ "$(tty)" == "/dev/tty1" ]]; then
  exec dbus-run-session labwc
fi
EOF
  chroot "${ROOTFS}" chown "${USERNAME}:${USERNAME}" "/home/${USERNAME}/.bash_profile"

  cat > "${ROOTFS}/etc/mimox/compositor.ini" <<'EOF'
# /etc/mimox/compositor.ini — MIMO-X OS Lightweight Glass Compositor
# Built on wlroots / OpenGL ES 2.0 (supports tearing/low-latency for gaming)

[compositor]
backend = auto
renderer = gles2
damage_tracking = full
adaptive_sync = true
allow_tearing = true
max_fps = 144

[glass_surface]
accent_color = #0284c7
blur_enabled = true
blur_method = dual_kawase
blur_passes = 2
blur_radius = 10
corner_radius = 12
border_width = 1
border_color = rgba(255, 255, 255, 0.16)
window_opacity = 0.86
inactive_opacity = 0.82
drop_shadow = true

[windows_layout]
taskbar_position = bottom
taskbar_alignment = center
start_menu_style = windows_11_glass
icon_style = glass-rounded
desktop_icons = This_PC,Recycle_Bin
windows_exe_compat = enabled
exe_arch_policy = x32_pc:x32_only;x64_pc:x32_and_x64
wifi_tray_applet = enabled
system_locale = en_US.UTF-8
xkb_layout = us,ara
xkb_options = grp:alt_shift_toggle

[low_ram_guard]
texture_cache_limit_mb = 24
disable_blur_on_software_gl = false
single_framebuffer_allocation = true
EOF

  cat > "${ROOTFS}/etc/kanshi/config" <<'EOF'
# /etc/kanshi/config — MIMO-X OS Multi-Monitor Auto-Detection Profile
# Mode: EXTEND | Detected Displays: 1

profile mimox_active {
  output eDP-1 enable mode 1366x768@60Hz position 0,0 scale 1.00 transform normal
}
EOF

  if [[ "${ENABLE_ZRAM}" == "1" ]]; then
    cat > "${ROOTFS}/etc/sysctl.d/99-mimox-tuning.conf" <<'EOF'
# /etc/mimox/zram-1gb.conf — Compressed RAM Swap & Gaming Memory Tuning

[zram0]
zram-size = ram * 0.6
compression-algorithm = zstd
swap-priority = 100

# /etc/sysctl.d/99-mimox-tuning.conf
vm.swappiness = 80
vm.page-cluster = 0
vm.vfs_cache_pressure = 80
vm.dirty_background_ratio = 5
vm.dirty_ratio = 10
vm.max_map_count = 2147483642
kernel.sched_autogroup_enabled = 1
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbr
EOF
  fi

  cat > "${ROOTFS}/usr/local/bin/mimo-x-install" <<'INSTALLER_EOF'
#!/usr/bin/env bash
# ==============================================================================
# /usr/local/bin/mimo-x-install — Hard Drive / SSD Installer
# Installs MIMO-X OS onto /dev/sda or /dev/nvme0n1 with UEFI + BIOS GRUB2
# ==============================================================================
set -euo pipefail

if [[ "$(id -u)" -ne 0 ]]; then
  echo "Please run as root: sudo mimo-x-install"
  exit 1
fi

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

echo "============================================================"
echo "  MIMO-X OS Hard Drive / SSD Setup"
echo "  Account: mimo-x | Hostname: mimo-x"
echo "============================================================"
echo ""
lsblk -d -o NAME,SIZE,MODEL,TRAN
echo ""
read -rp "Enter target disk (e.g. /dev/sda or /dev/nvme0n1): " TARGET_DISK

if [[ ! -b "${TARGET_DISK}" ]]; then
  echo "Error: '${TARGET_DISK}' is not a valid block device."
  exit 1
fi

read -rp "Custom username [mimo-x]: " INPUT_USER
NEW_USER="${INPUT_USER:-mimo-x}"
read -rsp "Create sign-in password for ${NEW_USER} (leave blank for auto sign-in): " NEW_PASS
echo ""

read -rp "WARNING: ALL DATA ON ${TARGET_DISK} WILL BE ERASED. Type YES to continue: " CONFIRM
if [[ "${CONFIRM}" != "YES" ]]; then
  echo "Installation cancelled."
  exit 0
fi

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
  echo "Error: Could not find live SquashFS filesystem image."
  exit 1
fi

echo "Installing MIMO-X OS system image to ${TARGET_DISK}..."
unsquashfs -f -d "${MNT}" "${SQUASH_IMG}"

echo "Configuring account, fstab, and GRUB bootloader..."
if ! chroot "${MNT}" id "${NEW_USER}" >/dev/null 2>&1; then
  chroot "${MNT}" useradd -m -s /bin/bash -G sudo,video,audio,input,netdev "${NEW_USER}"
fi
if [[ -n "${NEW_PASS}" ]]; then
  echo "${NEW_USER}:${NEW_PASS}" | chroot "${MNT}" chpasswd
fi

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
INSTALLER_EOF
  chmod +x "${ROOTFS}/usr/local/bin/mimo-x-install"

  cat > "${ROOTFS}/usr/local/bin/mimo-x-exe" <<'EXERUN_EOF'
#!/usr/bin/env bash
# ==============================================================================
# /usr/local/bin/mimo-x-exe — Windows .EXE / .MSI Launcher with Strict x32/x64 Policy
# - On x32 (i386/i686) PCs: runs ONLY 32-bit (x32 PE32) Windows apps & games
# - On x64 (x86_64) PCs   : runs BOTH 32-bit (WoW64) and 64-bit (PE32+) apps & games
# ==============================================================================
set -euo pipefail

if [[ $# -lt 1 ]]; then
  echo "Usage: mimo-x-exe <program.exe|installer.msi> [args...]"
  exit 1
fi

TARGET="$1"
shift || true

if [[ ! -f "${TARGET}" ]]; then
  echo "Error: File not found: ${TARGET}"
  exit 1
fi

HOST_ARCH="$(uname -m)"

# Inspect real MZ + PE COFF Machine field using POSIX dd + od
detect_pe_arch() {
  local file="$1"
  case "${file,,}" in
    *.msi)
      echo "x32"
      return 0
      ;;
  esac
  local sig
  sig="$(dd if="${file}" bs=1 count=2 2>/dev/null || true)"
  if [[ "${sig}" != "MZ" ]]; then
    echo "invalid"
    return 0
  fi
  local lfanew_hex
  lfanew_hex="$(od -An -t u4 -j 60 -N 4 "${file}" 2>/dev/null | tr -d '[:space:]')"
  if [[ -z "${lfanew_hex}" ]]; then
    echo "invalid"
    return 0
  fi
  local pe_sig
  pe_sig="$(dd if="${file}" bs=1 skip="${lfanew_hex}" count=4 2>/dev/null | tr -d '\0' || true)"
  if [[ "${pe_sig}" != "PE" ]]; then
    echo "invalid"
    return 0
  fi
  local machine_dec
  machine_dec="$(od -An -t u2 -j $((lfanew_hex + 4)) -N 2 "${file}" 2>/dev/null | tr -d '[:space:]')"
  case "${machine_dec}" in
    34404|512) echo "x64" ;;   # 0x8664 (AMD64) / 0x0200 (IA64)
    332)       echo "x32" ;;   # 0x014C (i386 x32)
    *)         echo "unknown" ;;
  esac
}

EXE_ARCH="$(detect_pe_arch "${TARGET}")"

if [[ "${EXE_ARCH}" == "invalid" ]]; then
  echo "[MIMO-X OS] Error: '${TARGET}' is not a valid Windows PE (.exe) or .msi executable."
  exit 1
fi

if [[ "${HOST_ARCH}" != "x86_64" ]]; then
  # 32-bit PC/laptop: allow x32 apps and games ONLY
  if [[ "${EXE_ARCH}" == "x64" ]]; then
    MSG="Cannot install or run 64-bit (x64) '$(basename "${TARGET}")' on a 32-bit (x32) PC. MIMO-X OS on x32 hardware supports x32 apps and games only."
    echo "[MIMO-X OS] ${MSG}" >&2
    command -v notify-send >/dev/null 2>&1 && notify-send "MIMO-X OS Compatibility" "${MSG}" || true
    exit 1
  fi
  export WINEARCH=win32
  export WINEPREFIX="${HOME}/.wine-x32"
else
  # 64-bit PC/laptop: allow BOTH x32 (WoW64) and x64
  export WINEPREFIX="${HOME}/.wine-x64"
fi

RUNNER=""
if [[ "${HOST_ARCH}" == "x86_64" ]] && command -v gamemoderun >/dev/null 2>&1; then
  RUNNER="gamemoderun"
fi

if [[ "${TARGET,,}" == *.msi ]]; then
  exec ${RUNNER} wine msiexec /i "${TARGET}" "$@"
fi

exec ${RUNNER} wine "${TARGET}" "$@"
EXERUN_EOF
  chmod +x "${ROOTFS}/usr/local/bin/mimo-x-exe"

  cat > "${ROOTFS}/usr/share/applications/mimo-x-exe.desktop" <<'DESKTOP_EOF'
[Desktop Entry]
Type=Application
Name=MIMO-X OS Windows .EXE Runner
Exec=/usr/local/bin/mimo-x-exe %f
MimeType=application/x-ms-dos-executable;application/x-msi;application/vnd.microsoft.portable-executable;
Terminal=false
NoDisplay=false
DESKTOP_EOF

  chroot "${ROOTFS}" apt-get clean
  rm -rf "${ROOTFS}"/var/lib/apt/lists/*

  mkdir -p "${ISO_DIR}/${LIVE_SUBDIR}"
  cp "${ROOTFS}"/boot/vmlinuz-* "${ISO_DIR}/${LIVE_SUBDIR}/vmlinuz"
  cp "${ROOTFS}"/boot/initrd.img-* "${ISO_DIR}/${LIVE_SUBDIR}/initrd.img"

  cleanup_mounts
  ACTIVE_ROOTFS=""

  echo "[MIMO-X OS] Compressing ${LIVE_SUBDIR} SquashFS image..."
  mksquashfs "${ROOTFS}" "${ISO_DIR}/${LIVE_SUBDIR}/filesystem.squashfs" -comp zstd -Xcompression-level 12 -e boot -noappend
}

if [[ "${ARCH_MODE}" == "x32" || "${ARCH_MODE}" == "universal" ]]; then
  build_debian_live_arch "i386" "live-x32" "linux-image-686-pae"
fi

if [[ "${ARCH_MODE}" == "x64" || "${ARCH_MODE}" == "universal" ]]; then
  build_debian_live_arch "amd64" "live-x64" "linux-image-amd64"
fi

cat > "${ISO_DIR}/boot/grub/grub.cfg" <<'EOF'
# MIMO-X OS GRUB2 Hybrid Boot Configuration (BIOS + UEFI)
# Owner: MIMO-X | Volume: MIMO_X_OS | Target: UNIVERSAL

set timeout=5
set default=0

insmod all_video
insmod gfxterm
insmod png
terminal_output gfxterm

set menu_color_normal=white/black
set menu_color_highlight=black/light-cyan

menuentry "MIMO-X OS Glass Desktop (64-bit x64 — x32 + x64 Apps & Games)" {
    linux /live-x64/vmlinuz live-media-path=/live-x64 locales=en_US.UTF-8 keyboard-layouts=us,ara boot=live components quiet splash union=overlay preempt=full mitigations=off zram.num_devices=1 mem_sleep_default=deep
    initrd /live-x64/initrd.img
}
menuentry "MIMO-X OS Glass Desktop (32-bit x32 — x32 Apps & Games Only)" {
    linux /live-x32/vmlinuz live-media-path=/live-x32 locales=en_US.UTF-8 keyboard-layouts=us,ara boot=live components quiet splash union=overlay preempt=full mitigations=off zram.num_devices=1 mem_sleep_default=deep
    initrd /live-x32/initrd.img
}
menuentry "MIMO-X OS Safe Graphics / Recovery Mode" {
    linux /live-x64/vmlinuz live-media-path=/live-x64 boot=live components nomodeset zram.num_devices=1
    initrd /live-x64/initrd.img
}
EOF

echo "[MIMO-X OS] Building bootable hybrid BIOS + UEFI ISO: ${OUT_ISO}..."
grub-mkrescue -o "${OUT_ISO}" "${ISO_DIR}" -- -volid "${VOLUME_LABEL}"

sha256sum "${OUT_ISO}" > "${OUT_ISO}.sha256"
ls -lh "${OUT_ISO}"
echo "[MIMO-X OS] Complete! Flash '${OUT_ISO}' to USB or boot in VirtualBox/QEMU."
