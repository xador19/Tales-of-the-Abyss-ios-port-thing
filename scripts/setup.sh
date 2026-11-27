#!/usr/bin/env bash
# bash 4 or newer (port.sh, which runs this, needs it too); macOS ships bash 3.2 as /bin/bash
if [ -z "${BASH_VERSION:-}" ] || [ "${BASH_VERSINFO:-0}" -lt 4 ]; then
  echo "this script needs bash 4 or newer, this is ${BASH_VERSION:-not bash} (macOS: brew install bash, then run it again)" >&2; exit 1
fi
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
EMSDK="${EMSDK:-$ROOT/tools/emsdk}"
EMSDK_VERSION="6.0.11"
web=1
[ "${1:-}" = "--native-only" ] && web=0

# emsdk looks for python3, which on Windows is the Microsoft Store stub; hand it a Python that runs.
if [ -z "${EMSDK_PYTHON:-}" ]; then
  case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*)
    for candidate in python py; do
      if "$candidate" -c 'import sys; sys.exit(sys.version_info < (3,))' > /dev/null 2>&1; then
        EMSDK_PYTHON="$(command -v "$candidate")"; export EMSDK_PYTHON; break
      fi
    done;;
  esac
fi

# The browser build needs the Emscripten SDK. It is never downloaded or installed from here (that would fetch and run code
# from someone else's servers): install emsdk $EMSDK_VERSION yourself and point EMSDK at it, or build with --native-only.
if [ "$web" = 1 ] && [ ! -f "$EMSDK/emsdk_env.sh" ]; then
  echo "the browser build needs the Emscripten SDK $EMSDK_VERSION, which is not installed here: install it yourself and set" >&2
  echo "EMSDK to its folder (now $EMSDK), or build only the native program with --native-only (make_ipa.sh does)" >&2
  exit 1
fi

if [ ! -f "$ROOT/third_party/wgpu-native/lib/libwgpu_native.a" ]; then
  echo "== fetching wgpu-native for the native runner"
  "$ROOT/scripts/fetch_wgpu.sh"
fi

case "$(uname -s)" in MINGW*|MSYS*)
  # Windows builds are not part of this fork (it builds the iPhone app on a Mac): nothing is fetched for them.
  echo "this fork builds on macOS for iOS; Windows builds are not supported here" >&2
  exit 1;;
esac

cxx_tools=1  # the tools get no AVX2 flags
. "$ROOT/scripts/cxx.sh"
cmake -S "$ROOT" -B "$ROOT/build/tools" -G Ninja -DCMAKE_BUILD_TYPE=Release "${cxx_flags[@]}" > /dev/null
ninja -C "$ROOT/build/tools" eerecomp vurecomp
echo "== ready"
