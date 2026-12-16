# MIMO-X OS (MIMOWS) — Build Guide

## Option A: Single-Script Build (`MIMO-X OS.sh`)
Run directly on Debian 12 or Ubuntu 24.04 (requires ~12 GB free space):
```bash
chmod +x "MIMO-X OS.sh"
sudo "./MIMO-X OS.sh" amd64
```
This automatically extracts all configuration files, wallpaper, logo, drivers, Wine, and builds `MIMO-X OS.iso`.

## Option B: Build in the Cloud (GitHub Actions)
1. Upload the extracted `.zip` kit to a GitHub repository.
2. Open **Actions -> Build MIMO-X OS ISO -> Run workflow**, choose `amd64` or `i386`.
3. Download the compiled **`MIMO-X OS.iso`** artifact.
