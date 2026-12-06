#!/usr/bin/env bash
set -Eeuo pipefail
dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
archive=Lemvori-Care-Linux-ubuntu24.04-amd64-8130a41.zip
cd "$dir/stage"
deb=lemvori-care-native_3.13.0+182049.patient-chart.8130a41_amd64.deb
server=lemvori-care-api-ubuntu24.04-amd64
publisher=Lemvori-Control-ubuntu24.04-amd64
source=Serenia-8130a41-server-source.tar.gz
guide=ПОЧАТОК.md
[[ $(dpkg-deb -f "$deb" Package) == solvia-native ]]
[[ $(dpkg-deb -f "$deb" Version) == 3.13.0+182049.patient-chart.8130a41 ]]
[[ $(dpkg-deb -f "$deb" Architecture) == amd64 ]]
dpkg-deb --contents "$deb" > "$dir/contents-of-deb.txt"
grep -q '/usr/share/applications/lemvori-care-admin.desktop' "$dir/contents-of-deb.txt"
grep -q '/usr/share/applications/solvia-native.desktop' "$dir/contents-of-deb.txt"
readelf -h "$server" | awk '/Machine:/ { expected = /X86-64/ } END { exit !expected }'
readelf -h "$publisher" | awk '/Machine:/ { expected = /X86-64/ } END { exit !expected }'
chmod 0755 "$server" "$publisher"
chmod 0644 "$deb" "$source" "$guide"
sha256sum "$deb" "$server" "$publisher" "$source" "$guide" > SHA256SUMS
chmod 0644 SHA256SUMS
python3 - "../$archive" "$deb" "$server" "$publisher" "$source" "$guide" SHA256SUMS <<'PY'
import hashlib
import pathlib
import sys
import zipfile

archive = pathlib.Path(sys.argv[1])
expected = sys.argv[2:]
with zipfile.ZipFile(archive, mode='w', compression=zipfile.ZIP_DEFLATED, compresslevel=6) as bundle:
    for artifact in expected:
        bundle.write(artifact)
with zipfile.ZipFile(archive) as bundle:
    assert bundle.namelist() == expected and bundle.testzip() is None
    for line in bundle.read('SHA256SUMS').decode().splitlines():
        wanted, filename = line.split('  ', 1)
        assert hashlib.sha256(bundle.read(filename)).hexdigest() == wanted
PY
cd "$dir"
sha256sum "$archive" > "$archive.sha256"
ls -lh "$archive" "$archive.sha256"
sha256sum -c "$archive.sha256"
