#!/usr/bin/env bash
# ==============================================================================
# MIMO-X OS Full Graphical Operating System Builder (Debian 12 + Glass Shell)
# Output File    : MIMO-X OS.iso (~1.4 - 2.0 GB Hybrid BIOS + UEFI Bootable ISO)
# Target CPUs    : x32 (i386/686-pae) + x64 (amd64)
# Owner / Admin  : mimo-x
# Hardware Floor : 1 GB RAM + zRAM
# Drivers        : GPU Mesa/Vulkan + Wi-Fi + Ethernet + Bluetooth + Audio + Brightness
# Windows .EXE   : Wine + Wine32 + Wine64 + mimo-x-exe
# Desktop UI     : Exact Custom MIMO-X OS Glass Desktop (index.html + mimox-agent)
# ==============================================================================
set -euo pipefail

if [[ "$(id -u)" -ne 0 ]]; then
  echo "Please run as root: sudo ./build-mimo-x-os-iso.sh"
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VOLUME_LABEL="MIMO_X_OS"
HOSTNAME="mimo-x"
USERNAME="mimo-x"
ARCH_MODE="universal"
ENABLE_GAMING="1"
ENABLE_WINE="1"
ENABLE_ZRAM="1"
DEBIAN_SUITE="bookworm"
WORKDIR="${SCRIPT_DIR}/mimo-x-os-build"
ISO_DIR="${WORKDIR}/iso-root"
OUT_ISO="${SCRIPT_DIR}/MIMO-X OS.iso"

if [[ ! -f "${SCRIPT_DIR}/desktop-shell/index.html" ]]; then
  if [[ -f "${SCRIPT_DIR}/dist/index.html" ]]; then
    mkdir -p "${SCRIPT_DIR}/desktop-shell"
    cp -r "${SCRIPT_DIR}/dist/." "${SCRIPT_DIR}/desktop-shell/"
  else
    echo "Error: desktop-shell/index.html not found in ${SCRIPT_DIR}."
    echo "Please extract the complete MIMO-X-OS-Full-Build-Kit.tar archive (including desktop-shell/, mimox-agent.mjs, and mimox-custom-config.json)."
    exit 1
  fi
fi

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

  # Prevent chroot apt package maintainer scripts from starting host/chroot daemons during build
  cat > "${ROOTFS}/usr/sbin/policy-rc.d" <<'EOF'
#!/bin/sh
exit 101
EOF
  chmod +x "${ROOTFS}/usr/sbin/policy-rc.d"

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
    dbus dbus-x11 policykit-1 ca-certificates curl xdg-utils desktop-file-utils libnotify-bin \
    xserver-xorg xserver-xorg-core xserver-xorg-video-all xserver-xorg-input-all \
    x11-xserver-utils xinit mesa-vulkan-drivers libgl1-mesa-dri \
    nodejs chromium openbox obconf picom rofi feh imagemagick arandr xdotool wmctrl zenity \
    pcmanfm gvfs gvfs-backends xfce4-terminal mousepad htop galculator \
    scrot xfce4-screenshooter xclip ffmpeg simplescreenrecorder \
    brightnessctl upower acpid xfce4-power-manager \
    pipewire pipewire-pulse wireplumber pavucontrol alsa-utils pulseaudio-utils \
    lightdm lightdm-gtk-greeter light-locker \
    fonts-dejavu fonts-noto-core zram-tools \
    firmware-linux-free network-manager network-manager-gnome wpasupplicant wireless-tools iw rfkill bluez blueman parted e2fsprogs dosfstools squashfs-tools grub2-common grub-pc-bin grub-efi-amd64-bin grub-efi-ia32-bin efibootmgr util-linux netsurf-gtk mpv p7zip-full file-roller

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

  # Deploy the compiled MIMO-X Glass Desktop UI + Node hardware bridge daemon
  mkdir -p "${ROOTFS}/opt/mimox-os/desktop-shell" "${ROOTFS}/usr/share/pixmaps" "${ROOTFS}/usr/share/icons/hicolor/256x256/apps"
  cp -a "${SCRIPT_DIR}/desktop-shell/." "${ROOTFS}/opt/mimox-os/desktop-shell/"

  if [[ -f "${SCRIPT_DIR}/mimox-agent.mjs" ]]; then
    cp "${SCRIPT_DIR}/mimox-agent.mjs" "${ROOTFS}/opt/mimox-os/mimox-agent.mjs"
  else
    cat > "${ROOTFS}/opt/mimox-os/mimox-agent.mjs" <<'AGENT_EOF'
#!/usr/bin/env node
// ==============================================================================
// /opt/mimox-os/mimox-agent.mjs — MIMO-X OS Native Desktop Host & Hardware Daemon
// Serves compiled Glass Desktop UI on http://127.0.0.1:47821 and connects UI
// controls directly to Linux kernel/X11/PipeWire/NetworkManager/BlueZ/Wine.
// ==============================================================================
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';
import { execFile, exec, spawn } from 'node:child_process';
import { promisify } from 'node:util';

const execFileAsync = promisify(execFile);
const execAsync = promisify(exec);

const PORT = Number(process.env.MIMOX_PORT || 47821);
const BASE_DIR = process.env.MIMOX_BASE_DIR || '/opt/mimox-os';
const SHELL_DIR = path.join(BASE_DIR, 'desktop-shell');
const CONFIG_FILE = path.join(BASE_DIR, 'mimox-custom-config.json');
const STATE_FILE = path.join(os.homedir(), '.config', 'mimox-os', 'user-state.json');

const MIME_TYPES = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'application/javascript; charset=utf-8',
  '.mjs': 'application/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.png': 'image/png',
  '.svg': 'image/svg+xml',
  '.webp': 'image/webp',
  '.ico': 'image/x-icon',
  '.woff2': 'font/woff2',
  '.woff': 'font/woff',
  '.ttf': 'font/ttf',
};

const X11_ENV = {
  ...process.env,
  DISPLAY: process.env.DISPLAY || ':0',
};

async function runCmd(bin, args = [], opts = {}) {
  try {
    const { stdout, stderr } = await execFileAsync(bin, args, {
      timeout: opts.timeout || 5000,
      env: opts.env || X11_ENV,
      cwd: opts.cwd || os.homedir(),
    });
    return { ok: true, stdout: stdout.trim(), stderr: stderr.trim() };
  } catch (err) {
    return {
      ok: false,
      stdout: err?.stdout ? String(err.stdout).trim() : '',
      stderr: err?.stderr ? String(err.stderr).trim() : String(err?.message || err),
    };
  }
}

function readJsonBody(req) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    let total = 0;
    req.on('data', (chunk) => {
      total += chunk.length;
      if (total > 32 * 1024 * 1024) {
        reject(new Error('Payload too large'));
        req.destroy();
        return;
      }
      chunks.push(chunk);
    });
    req.on('end', () => {
      try {
        const raw = Buffer.concat(chunks).toString('utf8');
        resolve(raw ? JSON.parse(raw) : {});
      } catch (e) {
        reject(e);
      }
    });
    req.on('error', reject);
  });
}

function sendJson(res, status, data) {
  const payload = JSON.stringify(data);
  res.writeHead(status, {
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store',
  });
  res.end(payload);
}

function loadCustomConfig() {
  for (const candidate of [STATE_FILE, CONFIG_FILE]) {
    try {
      if (fs.existsSync(candidate)) {
        return JSON.parse(fs.readFileSync(candidate, 'utf8'));
      }
    } catch {
      // ignore malformed state file
    }
  }
  return { osName: 'MIMO-X OS', ownerName: 'MIMO-X' };
}

async function getMonitors() {
  const res = await runCmd('xrandr', ['--query']);
  if (!res.ok || !res.stdout) return [];
  const monitors = [];
  const lines = res.stdout.split('\n');
  for (let i = 0; i < lines.length; i++) {
    const m = lines[i].match(/^(\S+)\s+connected(?:\s+(primary))?\s*(.*)$/);
    if (!m) continue;
    const connector = m[1];
    const isPrimary = Boolean(m[2]);
    const rest = m[3] || '';
    const geomMatch = rest.match(/(\d+x\d+)\+\d+\+\d+/);
    let currentRes = geomMatch ? geomMatch[1] : '';
    let refreshRate = 60;
    const modes = [];
    for (let j = i + 1; j < lines.length; j++) {
      if (!/^\s+/.test(lines[j])) break;
      const modeLine = lines[j].trim();
      const modeMatch = modeLine.match(/^(\d+x\d+)\s+(.*)$/);
      if (modeMatch) {
        modes.push(modeMatch[1]);
        if (modeMatch[2].includes('*')) {
          currentRes = modeMatch[1];
          const rateMatch = modeMatch[2].match(/(\d+\.\d+)\*/);
          if (rateMatch) refreshRate = Math.round(parseFloat(rateMatch[1]));
        }
      }
    }
    monitors.push({
      id: 'disp-' + (monitors.length + 1),
      name: (connector.startsWith('eDP') ? 'Internal Display' : 'External Monitor') + ' (' + connector + ')',
      connector,
      resolution: currentRes || modes[0] || '1920x1080',
      scale: 100,
      refreshRate,
      orientation: 'landscape',
      brightness: 100,
      isPrimary: isPrimary || monitors.length === 0,
      connected: true,
      hardwareDetected: true,
    });
  }
  return monitors;
}

async function getAudioStatus() {
  let volumeLevel = 75;
  let muted = false;
  const volRes = await runCmd('pactl', ['get-sink-volume', '@DEFAULT_SINK@']);
  if (volRes.ok) {
    const pct = volRes.stdout.match(/(\d+)%/);
    if (pct) volumeLevel = Math.min(100, Math.max(0, Number(pct[1])));
  } else {
    const amx = await runCmd('amixer', ['get', 'Master']);
    const pct = amx.stdout.match(/\[(\d+)%\]/);
    if (pct) volumeLevel = Math.min(100, Math.max(0, Number(pct[1])));
  }
  const muteRes = await runCmd('pactl', ['get-sink-mute', '@DEFAULT_SINK@']);
  if (muteRes.ok) {
    muted = /yes/i.test(muteRes.stdout);
  }
  return { volumeLevel, muted };
}

async function getBrightness() {
  const res = await runCmd('brightnessctl', ['-m']);
  if (res.ok && res.stdout) {
    const parts = res.stdout.split(',');
    if (parts[3]) {
      const n = parseInt(parts[3].replace('%', ''), 10);
      if (!Number.isNaN(n)) return Math.max(10, Math.min(100, n));
    }
  }
  return null;
}

async function getNetworkStatus() {
  const radioRes = await runCmd('nmcli', ['radio', 'wifi']);
  const wifiRadio = radioRes.ok ? !/disabled/i.test(radioRes.stdout) : true;
  const devRes = await runCmd('nmcli', ['-t', '-f', 'DEVICE,TYPE,STATE,CONNECTION', 'device']);
  let kind = 'offline';
  let online = false;
  let activeName = '';

  if (devRes.ok && devRes.stdout) {
    for (const line of devRes.stdout.split('\n')) {
      const [dev, type, state, conn] = line.split(':');
      if (state === 'connected') {
        online = true;
        activeName = conn || dev;
        if (type === 'ethernet') kind = 'ethernet';
        else if (type === 'wifi') kind = 'wifi';
        else kind = 'wifi';
        break;
      }
    }
  }

  const wifiListRes = await runCmd('nmcli', ['-t', '-f', 'IN-USE,SSID,SIGNAL,SECURITY', 'dev', 'wifi', 'list', '--rescan', 'no']);
  const wifiNetworks = [];
  if (wifiListRes.ok && wifiListRes.stdout) {
    const seen = new Set();
    for (const line of wifiListRes.stdout.split('\n')) {
      const parts = line.split(':');
      const ssid = parts[1];
      if (!ssid || seen.has(ssid)) continue;
      seen.add(ssid);
      wifiNetworks.push({
        active: parts[0] === '*',
        ssid,
        signal: Number(parts[2] || 0),
        security: parts[3] || 'Open',
      });
    }
  }

  return { online, kind, activeName, wifiEnabled: wifiRadio, wifiNetworks: wifiNetworks.slice(0, 12) };
}

async function getBluetoothStatus() {
  const rfRes = await runCmd('rfkill', ['list', 'bluetooth']);
  const softBlocked = /Soft blocked:\s*yes/i.test(rfRes.stdout || '');
  const showRes = await runCmd('bluetoothctl', ['show']);
  const hasController = showRes.ok && /Controller\s+/i.test(showRes.stdout);
  const powered = hasController && /Powered:\s*yes/i.test(showRes.stdout);
  const devsRes = await runCmd('bluetoothctl', ['devices']);
  const devices = [];
  if (devsRes.ok && devsRes.stdout) {
    for (const line of devsRes.stdout.split('\n')) {
      const m = line.match(/^Device\s+(\S+)\s+(.+)$/);
      if (m) devices.push({ id: m[1], name: m[2], connected: true });
    }
  }
  return { available: hasController, enabled: powered && !softBlocked, devices };
}

async function getBatteryStatus() {
  try {
    const base = '/sys/class/power_supply';
    if (!fs.existsSync(base)) return { supported: false, levelPct: null, charging: false };
    const entries = fs.readdirSync(base).filter((e) => e.startsWith('BAT'));
    if (entries.length === 0) return { supported: false, levelPct: null, charging: false };
    const batDir = path.join(base, entries[0]);
    const cap = parseInt(fs.readFileSync(path.join(batDir, 'capacity'), 'utf8').trim(), 10);
    const st = fs.readFileSync(path.join(batDir, 'status'), 'utf8').trim();
    return {
      supported: !Number.isNaN(cap),
      levelPct: Number.isNaN(cap) ? null : cap,
      charging: /charging|full/i.test(st),
    };
  } catch {
    return { supported: false, levelPct: null, charging: false };
  }
}

async function getProcessesAndDisks() {
  const [psRes, lsblkRes] = await Promise.all([
    runCmd('ps', ['-eo', 'pid,comm,%cpu,rss', '--sort=-%cpu']),
    runCmd('lsblk', ['-J', '-d', '-b', '-o', 'NAME,SIZE,MODEL,TRAN,TYPE']),
  ]);
  const processes = [];
  if (psRes.ok && psRes.stdout) {
    for (const line of psRes.stdout.split('\n').slice(1, 21)) {
      const parts = line.trim().split(/\s+/);
      if (parts.length >= 4) {
        const rssKb = Number(parts[3] || 0);
        processes.push({
          pid: Number(parts[0]),
          name: parts[1],
          cpu: parts[2] + '%',
          mem: Math.round(rssKb / 1024) + ' MB',
        });
      }
    }
  }
  let disks = [];
  if (lsblkRes.ok && lsblkRes.stdout) {
    try {
      const parsed = JSON.parse(lsblkRes.stdout);
      disks = (parsed.blockdevices || [])
        .filter((d) => d.type === 'disk')
        .map((d) => ({
          device: '/dev/' + d.name,
          label: (d.model || d.name) + ' (' + Math.round(Number(d.size || 0) / (1024 * 1024 * 1024)) + ' GB)',
          bus: (d.tran || 'DISK').toUpperCase(),
          capacityGb: Math.max(1, Math.round(Number(d.size || 0) / (1024 * 1024 * 1024))),
        }));
    } catch {
      disks = [];
    }
  }
  return { processes, disks };
}

function resolveUserFolderPath(folderName) {
  const allowed = {
    Desktop: 'Desktop',
    Documents: 'Documents',
    Downloads: 'Downloads',
    Pictures: 'Pictures',
    Games: 'Games',
  };
  const sub = allowed[folderName] || 'Documents';
  const dir = path.join(os.homedir(), sub);
  fs.mkdirSync(dir, { recursive: true });
  return dir;
}

const server = http.createServer(async (req, res) => {
  const urlObj = new URL(req.url || '/', 'http://127.0.0.1:' + PORT);
  const pathname = decodeURIComponent(urlObj.pathname);

  try {
    if (pathname === '/api/mimox/status' && req.method === 'GET') {
      const [monitors, audio, brightness, network, bluetooth, battery, sysLists] = await Promise.all([
        getMonitors(),
        getAudioStatus(),
        getBrightness(),
        getNetworkStatus(),
        getBluetoothStatus(),
        getBatteryStatus(),
        getProcessesAndDisks(),
      ]);
      const totalMemMb = Math.round(os.totalmem() / (1024 * 1024));
      const freeMemMb = Math.round(os.freemem() / (1024 * 1024));
      const isLiveMedium = fs.existsSync('/run/live/medium') || fs.existsSync('/lib/live/mount/medium');

      sendJson(res, 200, {
        native: true,
        hostArch: process.arch === 'x64' ? 'x64' : 'x32',
        unameArch: os.machine ? os.machine() : process.arch,
        hostname: os.hostname(),
        username: os.userInfo().username,
        uptimeSec: Math.round(os.uptime()),
        cpuCores: os.cpus().length,
        cpuModel: os.cpus()[0]?.model || 'x86 Processor',
        loadAvg: os.loadavg(),
        totalMemMb,
        usedMemMb: Math.max(0, totalMemMb - freeMemMb),
        freeMemMb,
        installedToDisk: !isLiveMedium,
        monitors,
        audio,
        brightness,
        network,
        bluetooth,
        battery,
        processes: sysLists.processes,
        disks: sysLists.disks,
      });
      return;
    }

    if (pathname === '/api/mimox/volume' && req.method === 'POST') {
      const body = await readJsonBody(req);
      const level = Math.max(0, Math.min(100, Number(body.level ?? 75)));
      const muted = Boolean(body.muted);
      await runCmd('pactl', ['set-sink-mute', '@DEFAULT_SINK@', muted ? '1' : '0']);
      await runCmd('pactl', ['set-sink-volume', '@DEFAULT_SINK@', level + '%']);
      await runCmd('amixer', ['-q', 'sset', 'Master', level + '%', muted ? 'mute' : 'unmute']);
      sendJson(res, 200, { ok: true, level, muted });
      return;
    }

    if (pathname === '/api/mimox/brightness' && req.method === 'POST') {
      const body = await readJsonBody(req);
      const pct = Math.max(10, Math.min(100, Number(body.brightness ?? 100)));
      const r = await runCmd('brightnessctl', ['set', pct + '%']);
      sendJson(res, 200, { ok: r.ok, brightness: pct });
      return;
    }

    if (pathname === '/api/mimox/network' && req.method === 'POST') {
      const body = await readJsonBody(req);
      if (typeof body.airplaneMode === 'boolean') {
        await runCmd('rfkill', [body.airplaneMode ? 'block' : 'unblock', 'all']);
      }
      if (typeof body.wifiEnabled === 'boolean') {
        await runCmd('nmcli', ['radio', 'wifi', body.wifiEnabled ? 'on' : 'off']);
      }
      if (body.ssid) {
        const args = ['dev', 'wifi', 'connect', String(body.ssid)];
        if (body.password) args.push('password', String(body.password));
        const conn = await runCmd('nmcli', args, { timeout: 20000 });
        sendJson(res, conn.ok ? 200 : 400, { ok: conn.ok, message: conn.stdout || conn.stderr });
        return;
      }
      sendJson(res, 200, { ok: true });
      return;
    }

    if (pathname === '/api/mimox/bluetooth' && req.method === 'POST') {
      const body = await readJsonBody(req);
      const enabled = Boolean(body.enabled);
      await runCmd('rfkill', [enabled ? 'unblock' : 'block', 'bluetooth']);
      await runCmd('bluetoothctl', ['power', enabled ? 'on' : 'off']);
      sendJson(res, 200, { ok: true, enabled });
      return;
    }

    if (pathname === '/api/mimox/keyboard' && req.method === 'POST') {
      const body = await readJsonBody(req);
      const layouts = Array.isArray(body.layouts) && body.layouts.length > 0 ? body.layouts.slice(0, 2) : ['us'];
      const activeIdx = Math.max(0, Math.min(layouts.length - 1, Number(body.activeIndex || 0)));
      const ordered = activeIdx === 1 && layouts.length === 2 ? [layouts[1], layouts[0]] : layouts;
      await runCmd('setxkbmap', ['-layout', ordered.join(','), '-option', 'grp:alt_shift_toggle']);
      sendJson(res, 200, { ok: true, layouts: ordered });
      return;
    }

    if (pathname === '/api/mimox/displays' && req.method === 'POST') {
      const body = await readJsonBody(req);
      const monitors = Array.isArray(body.monitors) ? body.monitors : [];
      const mode = String(body.mode || 'extend');
      const liveOutputsRes = await runCmd('xrandr', ['--query']);
      const connectedOutputs = [];
      for (const l of (liveOutputsRes.stdout || '').split('\n')) {
        const m = l.match(/^(\S+)\s+connected/);
        if (m) connectedOutputs.push(m[1]);
      }
      for (let idx = 0; idx < connectedOutputs.length; idx++) {
        const output = connectedOutputs[idx];
        const cfg = monitors[idx] || {};
        const rot =
          cfg.orientation === 'portrait' ? 'right'
          : cfg.orientation === 'landscape-flipped' ? 'inverted'
          : cfg.orientation === 'portrait-flipped' ? 'left'
          : 'normal';
        const enabled =
          mode === 'primary-only' ? (cfg.isPrimary || idx === 0)
          : mode === 'secondary-only' ? (!cfg.isPrimary || connectedOutputs.length === 1)
          : true;
        if (!enabled) {
          await runCmd('xrandr', ['--output', output, '--off']);
        } else {
          const args = ['--output', output];
          if (cfg.resolution) args.push('--mode', String(cfg.resolution));
          if (cfg.refreshRate) args.push('--rate', String(cfg.refreshRate));
          args.push('--rotate', rot);
          if (idx === 0) args.push('--primary');
          else if (mode === 'duplicate') args.push('--same-as', connectedOutputs[0]);
          else args.push('--right-of', connectedOutputs[idx - 1]);
          const attempt = await runCmd('xrandr', args);
          if (!attempt.ok) {
            await runCmd('xrandr', ['--output', output, '--auto']);
          }
        }
      }
      sendJson(res, 200, { ok: true });
      return;
    }

    if (pathname === '/api/mimox/wallpaper' && req.method === 'POST') {
      const body = await readJsonBody(req);
      let imgPath = path.join(BASE_DIR, 'wallpaper.jpg');
      if (typeof body.dataUrl === 'string' && body.dataUrl.startsWith('data:image/')) {
        const b64 = body.dataUrl.split(',')[1] || '';
        const target = path.join(os.homedir(), '.config', 'mimox-os', 'wallpaper.jpg');
        fs.mkdirSync(path.dirname(target), { recursive: true });
        fs.writeFileSync(target, Buffer.from(b64, 'base64'));
        imgPath = target;
      } else if (typeof body.src === 'string' && body.src.startsWith('/')) {
        const rel = body.src.replace(/^\/+/, '');
        const candidate = path.join(SHELL_DIR, rel);
        if (fs.existsSync(candidate)) imgPath = candidate;
      }
      if (fs.existsSync(imgPath)) {
        await runCmd('feh', ['--bg-fill', imgPath]);
      }
      sendJson(res, 200, { ok: true });
      return;
    }

    if (pathname === '/api/mimox/exec' && req.method === 'POST') {
      const body = await readJsonBody(req);
      const command = String(body.command || '').trim();
      const cwd = body.cwd && fs.existsSync(String(body.cwd)) ? String(body.cwd) : os.homedir();
      if (!command) {
        sendJson(res, 400, { ok: false, stderr: 'Empty command' });
        return;
      }
      try {
        const { stdout, stderr } = await execAsync(command, {
          cwd,
          env: X11_ENV,
          timeout: 30000,
          maxBuffer: 1024 * 1024,
        });
        sendJson(res, 200, { ok: true, stdout, stderr, exitCode: 0, cwd });
      } catch (err) {
        sendJson(res, 200, {
          ok: false,
          stdout: err?.stdout ? String(err.stdout) : '',
          stderr: err?.stderr ? String(err.stderr) : String(err?.message || err),
          exitCode: typeof err?.code === 'number' ? err.code : 1,
          cwd,
        });
      }
      return;
    }

    if (pathname === '/api/mimox/launch-native' && req.method === 'POST') {
      const body = await readJsonBody(req);
      const allowedBins = {
        screenshot: ['xfce4-screenshooter'],
        recorder: ['simplescreenrecorder'],
        terminal: ['xfce4-terminal'],
        files: ['pcmanfm'],
        displays: ['arandr'],
        audio: ['pavucontrol'],
        bluetooth: ['blueman-manager'],
      };
      const cmd = allowedBins[String(body.app || '')];
      if (!cmd) {
        sendJson(res, 400, { ok: false, error: 'Unknown native tool' });
        return;
      }
      const child = spawn(cmd[0], cmd.slice(1), {
        detached: true,
        stdio: 'ignore',
        env: X11_ENV,
      });
      child.unref();
      sendJson(res, 200, { ok: true });
      return;
    }

    if (pathname === '/api/mimox/run-exe' && req.method === 'POST') {
      const body = await readJsonBody(req);
      const safeName = path.basename(String(body.fileName || 'app.exe'));
      const gamesDir = resolveUserFolderPath(String(body.folder || 'Games'));
      const targetPath = path.join(gamesDir, safeName);
      if (typeof body.binaryBase64 === 'string' && body.binaryBase64.length > 0) {
        fs.writeFileSync(targetPath, Buffer.from(body.binaryBase64, 'base64'));
      }
      if (!fs.existsSync(targetPath)) {
        sendJson(res, 404, { ok: false, error: 'Executable not found on disk: ' + targetPath });
        return;
      }
      const child = spawn('/usr/local/bin/mimo-x-exe', [targetPath], {
        detached: true,
        stdio: 'ignore',
        env: X11_ENV,
        cwd: gamesDir,
      });
      child.unref();
      sendJson(res, 200, { ok: true, launchedPath: targetPath });
      return;
    }

    if (pathname === '/api/mimox/power' && req.method === 'POST') {
      const body = await readJsonBody(req);
      const action = String(body.action || '');
      if (action === 'shutdown') {
        sendJson(res, 200, { ok: true });
        setTimeout(() => void runCmd('sudo', ['systemctl', 'poweroff']), 250);
        return;
      }
      if (action === 'restart') {
        sendJson(res, 200, { ok: true });
        setTimeout(() => void runCmd('sudo', ['systemctl', 'reboot']), 250);
        return;
      }
      if (action === 'lock') {
        await runCmd('dm-tool', ['lock']);
        sendJson(res, 200, { ok: true });
        return;
      }
      sendJson(res, 400, { ok: false, error: 'Unsupported power action' });
      return;
    }

    if (pathname === '/api/mimox/config' && req.method === 'POST') {
      const body = await readJsonBody(req);
      fs.mkdirSync(path.dirname(STATE_FILE), { recursive: true });
      fs.writeFileSync(STATE_FILE, JSON.stringify(body, null, 2));
      sendJson(res, 200, { ok: true });
      return;
    }

    if (pathname === '/api/mimox/install-disk' && req.method === 'POST') {
      const body = await readJsonBody(req);
      const disk = String(body.disk || '');
      const username = String(body.username || 'MIMO-X').toLowerCase().replace(/[^a-z0-9_-]/g, '') || 'mimo';
      const password = String(body.password || '');
      const hostname = String(body.hostname || 'mimo-x-pc').toLowerCase().replace(/[^a-z0-9-]/g, '-');
      if (!disk.startsWith('/dev/')) {
        sendJson(res, 400, { ok: false, error: 'Invalid target disk device' });
        return;
      }
      const args = [
        '/usr/local/bin/mimo-x-install',
        '--disk', disk,
        '--user', username,
        '--hostname', hostname,
        '--yes',
      ];
      if (password) {
        args.push('--password', password);
      }
      const installRes = await runCmd('sudo', args, { timeout: 600000 });
      sendJson(res, installRes.ok ? 200 : 500, {
        ok: installRes.ok,
        stdout: installRes.stdout,
        stderr: installRes.stderr,
      });
      return;
    }

    if (pathname === '/mimox-custom-config.json' && req.method === 'GET') {
      sendJson(res, 200, loadCustomConfig());
      return;
    }

    // Serve compiled desktop-shell static files
    const cleanRel = pathname === '/' ? 'index.html' : pathname.replace(/^\/+/, '');
    const resolved = path.resolve(SHELL_DIR, cleanRel);
    if (!resolved.startsWith(path.resolve(SHELL_DIR))) {
      res.writeHead(403);
      res.end('Forbidden');
      return;
    }

    let targetFile = resolved;
    if (!fs.existsSync(targetFile) || fs.statSync(targetFile).isDirectory()) {
      targetFile = path.join(SHELL_DIR, 'index.html');
    }

    if (!fs.existsSync(targetFile)) {
      res.writeHead(404);
      res.end('MIMO-X OS desktop-shell not found');
      return;
    }

    const ext = path.extname(targetFile).toLowerCase();
    const mime = MIME_TYPES[ext] || 'application/octet-stream';
    if (ext === '.html') {
      let html = fs.readFileSync(targetFile, 'utf8');
      if (!html.includes('__MIMOX_NATIVE__')) {
        html = html.replace(
          '</head>',
          '<script>window.__MIMOX_NATIVE__=true;</script></head>'
        );
      }
      res.writeHead(200, { 'Content-Type': mime, 'Cache-Control': 'no-store' });
      res.end(html);
      return;
    }

    res.writeHead(200, { 'Content-Type': mime });
    fs.createReadStream(targetFile).pipe(res);
  } catch (err) {
    sendJson(res, 500, { error: String(err?.message || err) });
  }
});

server.listen(PORT, '127.0.0.1', () => {
  console.log('[MIMO-X Agent] Desktop host & hardware bridge listening on http://127.0.0.1:' + PORT);
});
AGENT_EOF
  fi
  chmod +x "${ROOTFS}/opt/mimox-os/mimox-agent.mjs"

  if [[ -f "${SCRIPT_DIR}/mimox-custom-config.json" ]]; then
    cp "${SCRIPT_DIR}/mimox-custom-config.json" "${ROOTFS}/opt/mimox-os/mimox-custom-config.json"
  fi

  # Install exact active wallpaper & custom MIMO-X logo into X11 & LightDM Greeter
  WALLPAPER_SRC=""
  for candidate in     "${ROOTFS}/opt/mimox-os/desktop-shell/custom-wallpaper.jpg"     "${ROOTFS}/opt/mimox-os/desktop-shell/active-wallpaper.jpg"     "${ROOTFS}"/opt/mimox-os/desktop-shell/src/assets/images/mimows_wallpaper_modern_*.jpg     "${ROOTFS}"/opt/mimox-os/desktop-shell/src/assets/images/mimows_wallpaper_*.jpg; do
    if [[ -f "${candidate}" ]]; then
      WALLPAPER_SRC="${candidate}"
      break
    fi
  done
  if [[ -n "${WALLPAPER_SRC}" ]]; then
    cp "${WALLPAPER_SRC}" "${ROOTFS}/opt/mimox-os/wallpaper.jpg"
    cp "${WALLPAPER_SRC}" "${ROOTFS}/usr/share/pixmaps/mimox-wallpaper.jpg"
  fi

  LOGO_SRC=""
  for candidate in     "${ROOTFS}/opt/mimox-os/desktop-shell/custom-logo.png"     "${ROOTFS}"/opt/mimox-os/desktop-shell/src/assets/images/mimows_custom_logo_*.jpg     "${ROOTFS}"/opt/mimox-os/desktop-shell/assets/mimows_custom_logo_*.jpg; do
    if [[ -f "${candidate}" ]]; then
      LOGO_SRC="${candidate}"
      break
    fi
  done
  if [[ -n "${LOGO_SRC}" ]]; then
    chroot "${ROOTFS}" convert "${LOGO_SRC#${ROOTFS}}" /usr/share/pixmaps/mimox-logo.png || cp "${LOGO_SRC}" "${ROOTFS}/usr/share/pixmaps/mimox-logo.png"
    cp "${ROOTFS}/usr/share/pixmaps/mimox-logo.png" "${ROOTFS}/usr/share/icons/hicolor/256x256/apps/mimox-os.png"
  fi

  # Configure LightDM autologin & custom MIMO-X wallpaper + logo greeter
  mkdir -p "${ROOTFS}/etc/lightdm/lightdm.conf.d"
  cat > "${ROOTFS}/etc/lightdm/lightdm.conf.d/50-mimox.conf" <<EOF
[Seat:*]
autologin-user=${USERNAME}
autologin-user-timeout=0
user-session=openbox
EOF

  cat > "${ROOTFS}/etc/lightdm/lightdm-gtk-greeter.conf" <<'EOF'
[greeter]
background=/usr/share/pixmaps/mimox-wallpaper.jpg
default-user-image=/usr/share/pixmaps/mimox-logo.png
theme-name=Adwaita-dark
font-name=Sans 10
position=50%,center 50%,center
EOF

  mkdir -p "${ROOTFS}/etc/xdg/openbox" "${ROOTFS}/etc/mimox" "${ROOTFS}/usr/local/bin" "${ROOTFS}/usr/share/applications"
  mkdir -p "${ROOTFS}/home/${USERNAME}/.config/mimox-os" "${ROOTFS}/home/${USERNAME}/Desktop" "${ROOTFS}/home/${USERNAME}/Documents" "${ROOTFS}/home/${USERNAME}/Downloads" "${ROOTFS}/home/${USERNAME}/Pictures" "${ROOTFS}/home/${USERNAME}/Games"
  chown_target="/home/${USERNAME}"
  chroot "${ROOTFS}" chown -R "${USERNAME}:${USERNAME}" "${chown_target}"

  cat > "${ROOTFS}/etc/xdg/openbox/autostart" <<EOF
export LANG=en_US.UTF-8
setxkbmap -layout "us,ara" -option "grp:alt_shift_toggle" &
/etc/mimox/displays.sh &
if [ -f /opt/mimox-os/wallpaper.jpg ]; then
  feh --bg-fill /opt/mimox-os/wallpaper.jpg &
else
  xsetroot -solid "#0f172a" &
fi
picom --config /etc/mimox/picom.conf -b &
xfce4-power-manager &
light-locker &

node /opt/mimox-os/mimox-agent.mjs >/tmp/mimox-agent.log 2>&1 &
(
  for i in $(seq 1 40); do
    if curl -sf http://127.0.0.1:47821/api/mimox/status >/dev/null 2>&1; then
      break
    fi
    sleep 0.25
  done
  while true; do
    chromium \
      --app=http://127.0.0.1:47821 \
      --class=MimoxDesktopShell \
      --start-maximized \
      --no-first-run \
      --no-default-browser-check \
      --disable-session-crashed-bubble \
      --disable-infobars \
      --noerrdialogs \
      --password-store=basic \
      --disable-dev-shm-usage \
      --autoplay-policy=no-user-gesture-required \
      >/tmp/mimox-shell.log 2>&1
    sleep 2
  done
) &
EOF

  cat > "${ROOTFS}/etc/xdg/openbox/rc.xml" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<openbox_config xmlns="http://openbox.org/3.4/rc">
  <desktops><number>1</number></desktops>
  <keyboard>
    <keybind key="Super_L"><action name="Execute"><command>rofi -show drun -show-icons</command></action></keybind>
    <keybind key="W-s"><action name="Execute"><command>rofi -show drun -show-icons</command></action></keybind>
    <keybind key="W-e"><action name="Execute"><command>pcmanfm</command></action></keybind>
    <keybind key="W-t"><action name="Execute"><command>xfce4-terminal</command></action></keybind>
    <keybind key="C-S-Escape"><action name="Execute"><command>xfce4-terminal -e htop</command></action></keybind>
    <keybind key="W-l"><action name="Execute"><command>dm-tool lock</command></action></keybind>
    <keybind key="W-d"><action name="ToggleShowDesktop"/></keybind>
    <keybind key="A-Tab"><action name="NextWindow"/></keybind>
    <keybind key="A-F4"><action name="Close"/></keybind>
    <keybind key="Print"><action name="Execute"><command>xfce4-screenshooter</command></action></keybind>
  </keyboard>
  <applications>
    <application class="MimoxDesktopShell">
      <decor>no</decor>
      <maximized>yes</maximized>
      <layer>below</layer>
      <skip_pager>yes</skip_pager>
      <skip_taskbar>yes</skip_taskbar>
    </application>
    <application title="*MIMO-X*">
      <decor>no</decor>
      <maximized>yes</maximized>
      <layer>below</layer>
      <skip_pager>yes</skip_pager>
      <skip_taskbar>yes</skip_taskbar>
    </application>
  </applications>
</openbox_config>
EOF

  cat > "${ROOTFS}/etc/mimox/picom.conf" <<'EOF'
# /etc/mimox/picom.conf — MIMO-X OS Glass Compositor (en_US.UTF-8 | us,ara)
# Uses XRender backend for 100% compatibility across Intel/AMD/NVIDIA, 1 GB RAM PCs & VMs
backend = "xrender";
vsync = true;

corner-radius = 12;
rounded-corners-exclude = [
  "window_type = 'dock'",
  "window_type = 'desktop'"
];

shadow = true;
shadow-radius = 8;
shadow-opacity = 0.35;
shadow-exclude = [
  "window_type = 'dock'",
  "window_type = 'desktop'"
];

active-opacity = 0.98;
inactive-opacity = 0.93;
frame-opacity = 0.92;

# Theme accent: #0284c7 | Icon Style: glass-rounded | Win EXE: enabled
EOF

  cat > "${ROOTFS}/etc/mimox/displays.sh" <<'EOF'
#!/usr/bin/env bash
# /etc/mimox/displays.sh — MIMO-X OS Multi-Monitor Auto-Configuration (EXTEND)
command -v xrandr >/dev/null 2>&1 || exit 0
ACTIVE_OUTPUTS=($(xrandr --query | awk '/ connected/{print $1}'))
[[ ${#ACTIVE_OUTPUTS[@]} -eq 0 ]] && exit 0

OUT_0="${ACTIVE_OUTPUTS[0]:-}"
if [[ -n "${OUT_0}" ]]; then
  xrandr --output "${OUT_0}" --mode 1366x768 --rate 60 --rotate normal --primary || xrandr --output "${OUT_0}" --auto --primary || true
fi
EOF
  chmod +x "${ROOTFS}/etc/mimox/displays.sh"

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
Icon=mimox-os
MimeType=application/x-ms-dos-executable;application/x-msi;application/vnd.microsoft.portable-executable;
Terminal=false
NoDisplay=false
DESKTOP_EOF

  rm -f "${ROOTFS}/usr/sbin/policy-rc.d"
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
