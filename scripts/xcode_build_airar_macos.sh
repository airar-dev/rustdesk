#!/usr/bin/env bash

set -euo pipefail
set +x

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
build_deps="${repo_root}/.build-deps"
key_file="${AIRAR_PUBLIC_KEY_FILE:-${repo_root}/config/airar_ed25519_public_key}"
cargo_bin="${AIRAR_CARGO_BIN:-${HOME}/.cargo/bin/cargo}"
codegen_bin="${AIRAR_CODEGEN_BIN:-${HOME}/.cargo/bin/flutter_rust_bridge_codegen}"
flutter_bin="${build_deps}/flutter/bin/flutter"
nasm_dir="${build_deps}/nasm-2.16.03"
vcpkg_root="${VCPKG_ROOT:-${build_deps}/vcpkg}"
vcpkg_installed_root="${VCPKG_INSTALLED_ROOT:-${vcpkg_root}/installed}"

fail() {
    printf 'error: AIRAR Xcode Rust build: %s\n' "$*" >&2
    exit 1
}

require_executable() {
    [[ -x "$1" ]] || fail "required executable is missing: $1"
}

[[ "$(uname -s)" == "Darwin" ]] || fail "macOS is required"
[[ "$(uname -m)" == "arm64" ]] || fail "this Phase 1 project supports Apple Silicon (arm64) only"
[[ -z "${AIRAR_PRIVATE_KEY+x}" ]] || fail "AIRAR_PRIVATE_KEY must never be supplied to a client build"
[[ -r "${key_file}" ]] || fail "public key is missing or unreadable: ${key_file}"
require_executable "${cargo_bin}"
require_executable "${codegen_bin}"
require_executable "${flutter_bin}"
require_executable "${nasm_dir}/nasm"
require_executable "${vcpkg_root}/vcpkg"
[[ -d "${vcpkg_installed_root}/arm64-osx" ]] || fail "vcpkg arm64-osx dependencies are missing under ${vcpkg_installed_root}"

rust_version="$(${cargo_bin} --version | awk '{print $2}')"
[[ "${rust_version}" == "1.81.0" ]] || fail "Rust 1.81.0 is required; found ${rust_version}"
flutter_version_file="${build_deps}/flutter/version"
[[ -r "${flutter_version_file}" ]] || fail "Flutter version file is missing: ${flutter_version_file}"
flutter_version="$(tr -d '\r\n' < "${flutter_version_file}")"
[[ "${flutter_version}" == "3.24.5" ]] || fail "Flutter 3.24.5 is required; found ${flutter_version}"
nasm_version="$(${nasm_dir}/nasm --version)"
[[ "${nasm_version}" == "NASM version 2.16.03 "* ]] || fail "NASM 2.16.03 is required; found ${nasm_version}"

public_key="$(tr -d '\r\n' < "${key_file}")"
[[ "${public_key}" =~ ^[A-Za-z0-9+/]{43}=$ ]] || fail "public key file must contain one Base64-encoded Ed25519 public key"
decoded_size="$(printf '%s' "${public_key}" | /usr/bin/openssl base64 -d -A | /usr/bin/wc -c | tr -d '[:space:]')"
[[ "${decoded_size}" == "32" ]] || fail "public key file must decode to exactly 32 bytes"

if [[ "${1:-}" == "--check-only" ]]; then
    printf 'AIRAR Xcode prerequisites are ready.\n'
    exit 0
fi

configuration="${CONFIGURATION:-Debug}"
case "${configuration}" in
    Debug)
        cargo_profile="debug"
        ;;
    Release|Profile)
        cargo_profile="release"
        ;;
    *)
        fail "unsupported Xcode configuration: ${configuration}"
        ;;
esac

if [[ "${ARCHS:-arm64}" != *arm64* || "${ARCHS:-arm64}" == *x86_64* ]]; then
    fail "Xcode must build only arm64; current ARCHS is '${ARCHS:-unset}'"
fi

export PATH="${build_deps}/flutter/bin:${nasm_dir}:${HOME}/.cargo/bin:/usr/bin:/bin:/usr/sbin:/sbin"
export VCPKG_ROOT="${vcpkg_root}"
export VCPKG_INSTALLED_ROOT="${vcpkg_installed_root}"
export AIRAR_ROLE=admin
export AIRAR_ID_SERVER="${AIRAR_HOST:-remote.airar.co}"
export AIRAR_RELAY_SERVER="$AIRAR_ID_SERVER"
export AIRAR_PUBLIC_KEY="${public_key}"
export MACOSX_DEPLOYMENT_TARGET=12.3

if [[ -x /opt/homebrew/opt/llvm/bin/llvm-config ]]; then
    export PATH="/opt/homebrew/opt/llvm/bin:${PATH}"
    export LLVM_CONFIG_PATH=/opt/homebrew/opt/llvm/bin/llvm-config
fi

bridge_source="${repo_root}/src/flutter_ffi.rs"
bridge_dart="${repo_root}/flutter/lib/generated_bridge.dart"
bridge_macos="${repo_root}/flutter/macos/Runner/bridge_generated.h"
bridge_ios="${repo_root}/flutter/ios/Runner/bridge_generated.h"
bridge_stamp="${repo_root}/flutter/macos/Flutter/ephemeral/.airar_bridge.sha256"
codegen_version="$(${codegen_bin} --version 2>&1)"
codegen_version="${codegen_version%%$'\n'*}"
bridge_fingerprint="$({ /usr/bin/shasum -a 256 "${bridge_source}"; printf '%s\n' "${codegen_version}"; } | /usr/bin/shasum -a 256 | awk '{print $1}')"
stored_fingerprint="$(cat "${bridge_stamp}" 2>/dev/null || true)"

if [[ ! -s "${bridge_dart}" || ! -s "${bridge_macos}" || ! -s "${bridge_ios}" || "${stored_fingerprint}" != "${bridge_fingerprint}" ]]; then
    printf 'AIRAR Xcode: generating Flutter/Rust bridge files.\n'
    mkdir -p "$(dirname "${bridge_stamp}")"
    RUST_LOG=info "${codegen_bin}" \
        --rust-input "${bridge_source}" \
        --dart-output "${bridge_dart}" \
        --c-output "${bridge_macos}"
    /usr/bin/sed -i '' \
        's/ffi.NativeFunction<ffi.Bool Function(DartPort/ffi.NativeFunction<ffi.Uint8 Function(DartPort/g' \
        "${bridge_dart}"
    /bin/cp "${bridge_macos}" "${bridge_ios}"
    printf '%s\n' "${bridge_fingerprint}" > "${bridge_stamp}"
fi

lock_file="${repo_root}/target/.airar-xcode-build.lock"
mkdir -p "$(dirname "${lock_file}")"
if ! /usr/bin/shlock -p $$ -f "${lock_file}"; then
    fail "another AIRAR Rust build is already using ${repo_root}/target"
fi
trap '/bin/rm -f "${lock_file}"' EXIT INT TERM

features="hwcodec,flutter,unix-file-copy-paste,screencapturekit"
printf 'AIRAR Xcode: building Rust core and service (%s, arm64).\n' "${configuration}"
cd "${repo_root}"
if [[ "${cargo_profile}" == "release" ]]; then
    "${cargo_bin}" build --locked --features "${features}" --lib --bin service --release
else
    "${cargo_bin}" build --locked --features "${features}" --lib --bin service
fi

rust_output="${repo_root}/target/${cargo_profile}"
rust_dylib="${rust_output}/liblibrustdesk.dylib"
rust_service="${rust_output}/service"
[[ -x "${rust_dylib}" ]] || fail "Cargo did not produce ${rust_dylib}"
[[ -x "${rust_service}" ]] || fail "Cargo did not produce ${rust_service}"
[[ "$(/usr/bin/file -b "${rust_dylib}")" == *arm64* ]] || fail "Rust dylib is not arm64: ${rust_dylib}"
[[ "$(/usr/bin/file -b "${rust_service}")" == *arm64* ]] || fail "Rust service is not arm64: ${rust_service}"

printf 'AIRAR Xcode: current Rust artifacts are ready in %s.\n' "${rust_output}"
