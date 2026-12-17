MIMO-X OS OPERATING SYSTEM — BUILD & BOOT GUIDE
========================================================================

OS Edition   : MIMO-X OS
Owner / User : MIMO-X
Volume Label : MIMO_X_OS
Hostname     : mimo-x
Architecture : UNIVERSAL (x32 i386 & x64 amd64 supported)
.EXE Policy  : x32 PC -> x32 apps/games only | x64 PC -> x32 + x64 apps/games
RAM Floor    : 1024 MB (1 GB RAM + zRAM)
Drivers      : GPU Mesa/Vulkan + Wi-Fi + Ethernet + Bluetooth + PipeWire + Brightness
Desktop UI   : Exact Custom MIMO-X Glass Desktop (desktop-shell/ + mimox-agent.mjs)

1. CORE MANIFEST ISO (128 KB) VS FULL OS ISO (~1.4–2.0 GB)
------------------------------------------------------------------------
- The 128 KB ISO created directly inside the browser is a valid El Torito
  core bootloader & manifest image containing /BOOT/MIMOX.BIN and your
  custom OS configuration + build scripts in /MIMOX/.
- A full standalone graphical OS ISO (Linux kernel + hardware drivers +
  your exact custom MIMO-X Glass Desktop UI + logo + wallpaper + Wine x32/x64)
  is compiled by running build-mimo-x-os-iso.sh on Ubuntu/Debian/WSL2 or
  via GitHub Actions cloud build.

2. OPTION A — BUILD FULL MIMO-X OS.iso ON GITHUB (NO LINUX NEEDED)
------------------------------------------------------------------------
  1. Download MIMO-X-OS-Full-Build-Kit.tar from MIMO-X OS ISO Studio.
  2. Extract the ENTIRE .tar archive into the root of your GitHub repository
     (preserving desktop-shell/, mimox-agent.mjs, mimox-custom-config.json,
     build-mimo-x-os-iso.sh, and .github/workflows/build-mimo-x-os-iso.yml).
  3. Open Actions -> "Build Full MIMO-X OS.iso (x32 + x64)" -> Click "Run workflow".
  4. When finished, download the "MIMO-X OS.iso" artifact.

3. OPTION B — BUILD LOCALLY ON UBUNTU / DEBIAN / WSL2
------------------------------------------------------------------------
  tar -xf MIMO-X-OS-Full-Build-Kit.tar
  sudo apt-get update
  sudo apt-get install -y debootstrap squashfs-tools xorriso grub-pc-bin grub-efi-amd64-bin grub-efi-ia32-bin mtools
  chmod +x build-mimo-x-os-iso.sh
  sudo ./build-mimo-x-os-iso.sh

4. INSTALL TO HARD DRIVE / SSD AFTER BOOTING THE FULL ISO
------------------------------------------------------------------------
  Open the "Install MIMO-X OS" wizard inside the live Glass Desktop, OR run
  inside Terminal:
    sudo mimo-x-install
