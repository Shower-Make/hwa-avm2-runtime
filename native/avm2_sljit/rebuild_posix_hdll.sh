#!/usr/bin/env bash
# Build `avm2_sljit.hdll` on Linux / macOS (x86_64 or arm64) using GCC or Clang.
# Usage:
#   HL_INCLUDE=/path/to/hashlink/include HL_LIB=/path/to/hashlink ./native/avm2_sljit/rebuild_posix_hdll.sh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"

CC_BIN="${CC:-gcc}"

if [[ -z "${HL_INCLUDE:-}" || -z "${HL_LIB:-}" ]]; then
  if command -v hl >/dev/null 2>&1; then
    HL_BIN_DIR="$(cd "$(dirname "$(command -v hl)")" && pwd)"
    if [[ -z "${HL_LIB:-}" ]]; then
      if [[ -f "${HL_BIN_DIR}/libhl.so" || -f "${HL_BIN_DIR}/libhl.dylib" ]]; then
        HL_LIB="${HL_BIN_DIR}"
      elif [[ -f "${HL_BIN_DIR}/../lib/libhl.so" || -f "${HL_BIN_DIR}/../lib/libhl.dylib" ]]; then
        HL_LIB="$(cd "${HL_BIN_DIR}/../lib" && pwd)"
      fi
    fi
    if [[ -z "${HL_INCLUDE:-}" ]]; then
      for cand in "${HL_BIN_DIR}/include" "${HL_BIN_DIR}/src" "${HL_BIN_DIR}/../include" "${HL_BIN_DIR}/../hl_build/src" "/usr/local/include" "/usr/include"; do
        if [[ -f "${cand}/hl.h" ]]; then
          HL_INCLUDE="$(cd "${cand}" && pwd)"
          break
        fi
      done
    fi
  fi
fi

HL_INC="${HL_INCLUDE:-/usr/local/include}"
HL_LIBDIR="${HL_LIB:-/usr/local/lib}"

OUT_DIR="${REPO_ROOT}/bin/hl/jit"
mkdir -p "${OUT_DIR}"

SHARED_FLAGS="-shared -fPIC"
if [[ "$(uname -s)" == "Darwin" ]]; then
  SHARED_FLAGS="-dynamiclib -fPIC"
fi

echo "[avm2_sljit] Building ${OUT_DIR}/avm2_sljit.hdll with ${CC_BIN} (HL_INC=${HL_INC}, HL_LIBDIR=${HL_LIBDIR})..."
"${CC_BIN}" -O3 ${SHARED_FLAGS} \
  -I"${HL_INC}" \
  -I"${SCRIPT_DIR}" \
  -I"${SCRIPT_DIR}/sljit_src" \
  "${SCRIPT_DIR}/avm2_sljit.c" \
  -L"${HL_LIBDIR}" -lhl -lm \
  -o "${OUT_DIR}/avm2_sljit.hdll"

cp "${OUT_DIR}/avm2_sljit.hdll" "${REPO_ROOT}/avm2_sljit.hdll"
echo "[avm2_sljit] Built ${OUT_DIR}/avm2_sljit.hdll and ${REPO_ROOT}/avm2_sljit.hdll successfully."
