#!/usr/bin/env bash
set -Eeuo pipefail
[[ $EUID == 0 ]] || { echo 'Запустіть через sudo bash install-lemvori.sh' >&2; exit 1; }
bundle=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
cd "$bundle"
mode=${1:-server}
if [[ $# -gt 0 ]]; then shift; fi
case $mode in
  server) ;;
  upgrade) set -- --upgrade "$@" ;;
  prepare-center) set -- --prepare-center "$@" ;;
  client) [[ $# == 0 ]] || exit 2 ;;
  *) echo 'Використання: sudo bash install-lemvori.sh [server|upgrade|prepare-center|client] [параметри сервера]' >&2; exit 2 ;;
esac
sha256sum -c SHA256SUMS
if [[ $mode != client ]]; then
  work=$(mktemp -d)
  trap 'rm -rf -- "$work"' EXIT
  tar -xzf Serenia-3.15.0-server-source.tar.gz -C "$work"
  bash "$work/Serenia-3.15.0/deploy/lemvori-care/install.sh" \
    --server-binary "$bundle/lemvori-care-api-ubuntu24.04-amd64" "$@"
fi
if [[ $mode != prepare-center ]]; then
  apt-get install -y "$bundle/lemvori-care-native_3.15.0+182055_amd64.deb"
fi
