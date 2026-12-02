#!/usr/bin/env bash
# ------------------------------------------------------------------------------
# build.sh — menggabungkan bundle (setup-autoscript-compat.sh + lib/*.sh)
# menjadi SATU file: dist/setup-autoscript-compat.sh
#
# Kenapa perlu: updater (update_script_from_repo) dan resume install mengunduh /
# menyalin satu file skrip. File hasil build inilah yang harus disajikan di
# UPDATE_SCRIPT_URL. Bundle dipakai saat pengembangan.
#
# Pemakaian:  bash build.sh [folder_output]      (default: ./dist)
# ------------------------------------------------------------------------------
set -euo pipefail

BUNDLE_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
OUT_DIR="${1:-${BUNDLE_DIR}/dist}"
MAIN="${BUNDLE_DIR}/setup-autoscript-compat.sh"
OUT="${OUT_DIR}/setup-autoscript-compat.sh"

shopt -s nullglob
parts=("${BUNDLE_DIR}"/lib/*.sh)
if (( ${#parts[@]} == 0 )); then
  echo "Folder lib/ kosong atau tidak ditemukan di ${BUNDLE_DIR}" >&2
  exit 1
fi

mkdir -p "${OUT_DIR}"
parts_tmp="$(mktemp)"
trap 'rm -f "${parts_tmp}"' EXIT

# Gabungkan semua bagian (urut nama file) ke satu berkas sementara.
for f in "${parts[@]}"; do
  cat "${f}"
  printf '\n'
done > "${parts_tmp}"

# Ganti blok loader (antara penanda BEGIN/END) dengan isi semua bagian.
awk -v pf="${parts_tmp}" '
  /# @@LOADER_BEGIN@@/ { while ((getline l < pf) > 0) print l; close(pf); skip=1; next }
  /# @@LOADER_END@@/   { skip=0; next }
  !skip { print }
' "${MAIN}" > "${OUT}"

chmod 755 "${OUT}"
bash -n "${OUT}"
echo "Berhasil: ${OUT} ($(wc -l < "${OUT}") baris, ${#parts[@]} bagian digabung)"
