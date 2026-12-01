#!/usr/bin/env bash
set -Eeuo pipefail
[[ $EUID -eq 0 ]] || { echo 'Run with sudo'; exit 1; }
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
build=${LEMVORI_NATIVE_BUILD_DIR:-"${SOLVIA_NATIVE_BUILD_DIR:-$root/build/native-linux}"}
for edition in reception admin clinical; do
    [[ -x "$build/lemvori-care-$edition" ]] || { echo "Missing $edition binary"; exit 1; }
done
install -D -m 0644 "$root/native/linux/brand.svg" /usr/share/icons/hicolor/scalable/apps/lemvori-care.svg
for edition in reception admin clinical; do
    install -m 0755 "$build/lemvori-care-$edition" "/usr/local/bin/lemvori-care-$edition"
    install -m 0644 "$root/native/linux/lemvori-care-$edition.desktop" "/usr/share/applications/lemvori-care-$edition.desktop"
done
update-desktop-database /usr/share/applications >/dev/null 2>&1 || true
echo 'Lemvori Care Reception, Admin and Clinical installed. Database untouched.'
