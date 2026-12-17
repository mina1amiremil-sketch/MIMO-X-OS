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
