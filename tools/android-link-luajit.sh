#!/usr/bin/env bash
# Portable Android linker wrapper for LuaJIT.
#
# hxcpp emits libraries after its linker flags, so it cannot place
# -Wl,--whole-archive around the LuaJIT archive from Build.xml. hxvlc also
# exports Lua symbols, which can override LuaJIT at runtime. This wrapper
# brackets only the LuaJIT archive.
#
# Usage, before a C++ Android build:
#   export CXX="$PWD/tools/android-link-luajit.sh"
#   lime build android -DandroidArm64
#
# The real compiler is resolved from (in order):
#   LUAJIT_REAL_CXX, CXX, ANDROID_NDK_ROOT/ANDROID_NDK_HOME, then the newest
#   NDK under ANDROID_SDK/ndk. No machine-specific path is hardcoded.
set -euo pipefail

wrapper_name="$(basename "$0")"

real_cxx="${LUAJIT_REAL_CXX:-}"
if [[ -z "$real_cxx" && -n "${CXX:-}" && "$(basename "$CXX")" != "$wrapper_name" ]]; then
  real_cxx="$CXX"
fi

if [[ -z "$real_cxx" ]]; then
  ndk_root="${ANDROID_NDK_ROOT:-${ANDROID_NDK_HOME:-}}"

  if [[ -z "$ndk_root" && -n "${ANDROID_SDK:-}" && -d "$ANDROID_SDK/ndk" ]]; then
    ndk_root="$(find "$ANDROID_SDK/ndk" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort -V | tail -n 1)"
  fi

  if [[ -n "$ndk_root" ]]; then
    candidate="$ndk_root/toolchains/llvm/prebuilt/linux-x86_64/bin/clang++"
    if [[ -x "$candidate" ]]; then
      real_cxx="$candidate"
    fi
  fi
fi

if [[ -z "$real_cxx" || ! -x "$real_cxx" ]]; then
  echo "android-link-luajit.sh: cannot find the Android clang++ compiler." >&2
  echo "Set ANDROID_NDK_ROOT, ANDROID_SDK, or LUAJIT_REAL_CXX before building." >&2
  exit 1
fi

args=()
for arg in "$@"; do
  case "$arg" in
    *libluajit-*.a)
      args+=("-Wl,--whole-archive" "$arg" "-Wl,--no-whole-archive")
      ;;
    *)
      args+=("$arg")
      ;;
  esac
done

exec "$real_cxx" "${args[@]}"
