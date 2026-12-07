#!/usr/bin/env bash
set -Eeuo pipefail
dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
cd "$dir/stage"
deb=lemvori-care-native_3.15.0+182055_amd64.deb
server=lemvori-care-api-ubuntu24.04-amd64
publisher=Lemvori-Control-ubuntu24.04-amd64
source=Serenia-3.15.0-server-source.tar.gz
guide=ПОЧАТОК.md
[[ $(dpkg-deb -f "$deb" Package) == solvia-native ]]
[[ $(dpkg-deb -f "$deb" Version) == 3.15.0+182055 ]]
[[ $(dpkg-deb -f "$deb" Architecture) == amd64 ]]
dpkg-deb --contents "$deb" > "$dir/contents-of-deb.txt"
grep -q '/usr/share/applications/lemvori-care-admin.desktop' "$dir/contents-of-deb.txt"
grep -q '/usr/share/applications/solvia-native.desktop' "$dir/contents-of-deb.txt"
readelf -h "$server" | awk '/Machine:/ { expected = /X86-64/ } END { exit !expected }'
readelf -h "$publisher" | awk '/Machine:/ { expected = /X86-64/ } END { exit !expected }'
installer=install-lemvori.sh
bash -n "$installer"
test "$("./$server" --version)" = 3.15.0
chmod 0755 "$server" "$publisher" "$installer"
chmod 0644 "$deb" "$source" "$guide"
sha256sum "$deb" "$server" "$publisher" "$source" "$guide" "$installer" > SHA256SUMS
chmod 0644 SHA256SUMS
sha256sum -c SHA256SUMS
