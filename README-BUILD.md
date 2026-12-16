# MIMO-X OS (MIMOWS) — Build Guide

## Option A: Build & Fast Download via GitHub Releases
1. Upload the extracted `.zip` kit to a GitHub repository.
2. Open **Actions -> Build MIMO-X OS ISO -> Run workflow**, choose `amd64` or `i386`.
3. When green, open **Releases** in your repository (not the throttled Actions artifact) to download **`MIMO-X OS.iso`** at full resumable CDN speed.

## Option B: Single-Script Build (`MIMO-X OS.sh`)
```bash
chmod +x "MIMO-X OS.sh"
sudo bash "MIMO-X OS.sh" amd64
```
