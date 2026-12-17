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

1. CORE MANIFEST ISO (128 KB) VS FULL OS ISO (~1.4 GB)
------------------------------------------------------------------------
- The 128 KB ISO created directly inside the browser is a valid El Torito
  core bootloader & manifest image containing /BOOT/MIMOX.BIN and your
  custom OS configuration + build scripts in /MIMOX/.
- A full standalone graphical OS ISO (Linux kernel + hardware drivers +
  Openbox/Picom/Tint2/PCManFM Glass Desktop + Wine x32/x64) is ~1.2 to 1.8 GB
  and is compiled by running build-mimo-x-os-iso.sh on Ubuntu/Debian/WSL2 or
  via GitHub Actions cloud build.

2. OPTION A — BUILD FULL ~1.4 GB MIMO-X OS.iso ON GITHUB (NO LINUX NEEDED)
------------------------------------------------------------------------
  1. Download the Full OS Build Kit (.tar) from MIMO-X OS ISO Studio.
  2. Upload build-mimo-x-os-iso.sh to the root of a GitHub repo and
     build-mimo-x-os-iso.yml to .github/workflows/build-mimo-x-os-iso.yml.
  3. Open Actions -> "Build Full MIMO-X OS.iso" -> Click "Run workflow".
  4. When finished, download the ~1.4 GB "MIMO-X OS.iso" artifact.

3. OPTION B — BUILD LOCALLY ON UBUNTU / DEBIAN / WSL2
------------------------------------------------------------------------
  sudo apt-get update
  sudo apt-get install -y debootstrap squashfs-tools xorriso grub-pc-bin grub-efi-amd64-bin grub-efi-ia32-bin mtools
  chmod +x build-mimo-x-os-iso.sh
  sudo ./build-mimo-x-os-iso.sh

4. INSTALL TO HARD DRIVE / SSD AFTER BOOTING THE FULL ISO
------------------------------------------------------------------------
  Open terminal inside the live desktop and run:
    sudo mimo-x-install
