#!/usr/bin/env bash
set -Eeuo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
build_dir=${SOLVIA_NATIVE_BUILD_DIR:-"$root/build/native-linux"}
cmake -S "$root/native/linux" -B "$build_dir" -DCMAKE_BUILD_TYPE=Release
cmake --build "$build_dir" --parallel "${SOLVIA_BUILD_JOBS:-2}"
echo "Lemvori Care Qt Native: $build_dir/lemvori-care-{reception,admin,clinical}"
