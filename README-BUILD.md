# MIMO-X OS (MIMOWS) — Build Guide

## Option A: Build in the Cloud (GitHub Actions)
1. Upload the extracted `.zip` kit to a GitHub repository.
2. Open **Actions -> Build MIMO-X OS ISO -> Run workflow**, choose `amd64` or `i386`.
3. Download the compiled **`MIMO-X OS.iso`** artifact.

## Option B: Single-Script Build (`MIMO-X OS.sh`)
Run on Debian 12 or Ubuntu 24.04 (requires ~12 GB free space; Ubuntu hosts automatically run inside a Debian 12 Docker container if Docker is installed):
```bash
chmod +x "MIMO-X OS.sh"
sudo bash "MIMO-X OS.sh" amd64
```
