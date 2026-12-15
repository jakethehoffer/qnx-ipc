#!/usr/bin/env bash
# Builds the API reference of qnx-ipc and qnx-resmgr into docs/api, served by GitHub Pages at
# https://jakethehoffer.github.io/qnx-ipc/api/ (the crates.io "documentation" link).
# qnx-ipc-sys is left out: its items are generated from the QNX SDP headers.
#
#   tools/api-docs.sh
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
# shellcheck disable=SC1091
source tools/env.sh
export CARGO_TARGET_DIR="$HOME/build/qnx-ipc-apidocs"
rm -rf "$CARGO_TARGET_DIR/x86_64-unknown-linux-gnu/doc"
env -u RUSTC cargo doc --no-deps -p qnx-native-ipc -p qnx-resmgr --target x86_64-unknown-linux-gnu
rm -rf docs/api
mkdir -p docs/api
cp -r "$CARGO_TARGET_DIR/x86_64-unknown-linux-gnu/doc"/. docs/api/
echo "api docs: docs/api"
