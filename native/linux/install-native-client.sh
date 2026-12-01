#!/usr/bin/env bash
# Installs Qt client only. NEVER touches PostgreSQL, SOLVIA services or patient data.
set -Eeuo pipefail
[[ $EUID -eq 0 ]] || { echo 'Запустіть sudo bash native/linux/install-native-client.sh' >&2; exit 1; }
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
binary=${SOLVIA_NATIVE_BINARY:-"$root/build/native-linux/lemvori-care-native"}
[[ -x $binary ]] || { echo 'Немає зібраного lemvori-care-native; спершу bash native/linux/build-native.sh' >&2; exit 1; }
install -m 0755 "$binary" /usr/local/bin/lemvori-care-native
install -D -m 0644 "$root/native/linux/brand.svg" /usr/share/icons/hicolor/scalable/apps/lemvori-care.svg
install -m 0644 "$root/native/linux/lemvori-care-native.desktop" /usr/share/applications/lemvori-care-native.desktop
install -m 0644 "$root/native/linux/lemvori-care-admin.desktop" /usr/share/applications/lemvori-care-admin.desktop
update-desktop-database /usr/share/applications >/dev/null 2>&1 || true
echo 'Встановлено Lemvori Care та Lemvori Care Admin.'
echo 'Сервер і база даних не змінені. Старі інсталяції не видаляються автоматично.'
