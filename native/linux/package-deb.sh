#!/usr/bin/env bash
# Self-contained *package structure* for Ubuntu 24.04; Qt shared libraries stay
# system packages and are installed by apt through Depends. No patient data.
set -Eeuo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
build=${SOLVIA_NATIVE_BUILD_DIR:-"$root/build/native-linux"}
editions=(reception admin clinical)
[[ -s "$build/lemvori-native-version.txt" ]] || { echo "Build version file missing; configure CMake first" >&2; exit 1; }
version=$(<"$build/lemvori-native-version.txt")
if [[ -n ${SOLVIA_NATIVE_VERSION:-} && $SOLVIA_NATIVE_VERSION != "$version" ]]; then echo "Package version differs from compiled application" >&2; exit 1; fi
for edition in "${editions[@]}"; do [[ -x "$build/lemvori-care-$edition" ]] || { echo "Missing $edition binary" >&2; exit 1; }; done
command -v dpkg-deb >/dev/null || { echo "Потрібен dpkg-deb" >&2; exit 1; }
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
install -d "$stage/DEBIAN" "$stage/usr/bin" "$stage/usr/share/applications" \
    "$stage/usr/share/icons/hicolor/scalable/apps"
install -d "$stage/usr/lib/lemvori-care"
install -m 0755 "$root/deploy/lemvori-care/install-publisher-key.sh" "$stage/usr/lib/lemvori-care/install-publisher-key"
for edition in "${editions[@]}"; do install -m 0755 "$build/lemvori-care-$edition" "$stage/usr/bin/lemvori-care-$edition"; done
install -m 0644 "$root/native/linux/brand.svg" "$stage/usr/share/icons/hicolor/scalable/apps/lemvori-care.svg"
for launcher in lemvori-care-reception lemvori-care-admin lemvori-care-clinical; do
    sed 's#^Exec=/usr/local/bin/#Exec=/usr/bin/#' \
        "$root/native/linux/$launcher.desktop" > "$stage/usr/share/applications/$launcher.desktop"
done
cat > "$stage/DEBIAN/control" <<EOF
Package: solvia-native
Version: $version
Architecture: amd64
Section: office
Priority: optional
Maintainer: LemvoriLab
Depends: pkexec, openssl, libssl3t64, util-linux, libqt6network6t64, libqt6printsupport6t64, libqt6quick6, libqt6quickcontrols2-6, qml6-module-qtqml, qml6-module-qtqml-models, qml6-module-qtqml-workerscript, qml6-module-qtquick, qml6-module-qtquick-controls, qml6-module-qtquick-dialogs, qml6-module-qt-labs-folderlistmodel, qml6-module-qtquick-layouts, qml6-module-qtquick-window, qml6-module-qtquick-templates, qml6-module-qtquick-shapes
Description: Lemvori Care and Lemvori Care Admin for Linux
 Native Qt Quick/QML workplace for Lemvori Care, connecting to the
 separate Lemvori Care C++ HTTPS API on port 8443. This package does not
 install a database, server or medical data cache.
EOF
outfile="$build/lemvori-care-native_${version}_amd64.deb"
dpkg-deb --root-owner-group --build "$stage" "$outfile"
dpkg-deb --info "$outfile"
echo "Пакет Lemvori Care: $outfile"
