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
