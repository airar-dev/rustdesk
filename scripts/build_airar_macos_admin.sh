#!/usr/bin/env bash

set +x
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
build_deps="${repo_root}/.build-deps"
key_file="${AIRAR_PUBLIC_KEY_FILE:-${1:-${repo_root}/id_ed25519.pub}}"
app_name="AIRAR Remote Admin"
artifact="${repo_root}/flutter/build/macos/Build/Products/Release/${app_name}.app"

fail() {
    printf 'AIRAR macOS Admin build error: %s\n' "$*" >&2
    exit 1
}

[[ "$(uname -s)" == "Darwin" ]] || fail "this Phase 1 build supports macOS only"
[[ "$(uname -m)" == "arm64" ]] || fail "this script builds the Apple Silicon (arm64) app only"
[[ -f "$key_file" && -r "$key_file" ]] || fail "public key file is missing or unreadable: $key_file"
[[ -z "${AIRAR_PRIVATE_KEY+x}" ]] || fail "AIRAR_PRIVATE_KEY must never be supplied to a client build"

public_key="$(tr -d '\r\n' < "$key_file")"
[[ "$public_key" =~ ^[A-Za-z0-9+/]{43}=$ ]] || fail "public key must be a single Base64-encoded Ed25519 public key"
decoded_size="$(printf '%s' "$public_key" | openssl base64 -d -A | wc -c | tr -d '[:space:]')"
[[ "$decoded_size" == "32" ]] || fail "public key must decode to exactly 32 bytes"

export PATH="${build_deps}/flutter/bin:${build_deps}/nasm-2.16.03:${HOME}/.cargo/bin:${PATH}"
for command_name in python3 cargo rustc rustfmt cargo-expand flutter flutter_rust_bridge_codegen pod clang xcodebuild openssl nasm; do
    command -v "$command_name" >/dev/null 2>&1 || fail "required command is not installed: $command_name"
done
[[ "$(rustc --version)" == "rustc 1.81.0 "* ]] || fail "Rust 1.81.0 is required by the official macOS build"
flutter_version="$(flutter --version)"
[[ "${flutter_version%%$'\n'*}" == "Flutter 3.24.5 "* ]] || fail "Flutter 3.24.5 is required by the official macOS build"
[[ "$(nasm --version)" == "NASM version 2.16.03 "* ]] || fail "NASM 2.16.03 is required by the official macOS build"

export VCPKG_ROOT="${VCPKG_ROOT:-${repo_root}/.build-deps/vcpkg}"
[[ -x "${VCPKG_ROOT}/vcpkg" ]] || fail "vcpkg is not bootstrapped at ${VCPKG_ROOT}"
vcpkg_installed_root="${VCPKG_INSTALLED_ROOT:-${VCPKG_ROOT}/installed}"
[[ -d "${vcpkg_installed_root}/arm64-osx" ]] || fail "vcpkg arm64-osx dependencies are not installed"
export VCPKG_INSTALLED_ROOT="$vcpkg_installed_root"

if [[ -x /opt/homebrew/opt/llvm/bin/llvm-config ]]; then
    export PATH="/opt/homebrew/opt/llvm/bin:${PATH}"
    export LLVM_CONFIG_PATH="/opt/homebrew/opt/llvm/bin/llvm-config"
fi

export AIRAR_ROLE=admin
export AIRAR_ID_SERVER=airar.synology.me
export AIRAR_RELAY_SERVER=airar.synology.me
export AIRAR_PUBLIC_KEY="$public_key"
export MACOSX_DEPLOYMENT_TARGET=12.3

cd "$repo_root"
printf 'Generating Flutter/Rust bridge files.\n'
(cd flutter && flutter pub get)
RUST_LOG=info flutter_rust_bridge_codegen \
    --rust-input ./src/flutter_ffi.rs \
    --dart-output ./flutter/lib/generated_bridge.dart \
    --c-output ./flutter/macos/Runner/bridge_generated.h
cp ./flutter/macos/Runner/bridge_generated.h ./flutter/ios/Runner/bridge_generated.h

printf 'Building AIRAR macOS Admin for arm64 with managed ID/relay endpoints.\n'
./build.py --flutter --hwcodec --unix-file-copy-paste --screencapturekit

[[ -d "$artifact" ]] || fail "build completed without the expected app: $artifact"
[[ -x "${artifact}/Contents/MacOS/${app_name}" ]] || fail "app executable is missing: ${app_name}"
[[ "$(file -b "${artifact}/Contents/MacOS/${app_name}")" == *"arm64"* ]] || fail "app executable is not arm64"
printf 'AIRAR macOS Admin app built: %s\n' "$artifact"
