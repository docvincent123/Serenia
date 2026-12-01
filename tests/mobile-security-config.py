"""Verify HTTPS enrollment and platform-specific HTTP restrictions."""
from pathlib import Path
import re
import xml.etree.ElementTree as ET

root = Path(__file__).resolve().parents[1]
manifest = ET.parse(root / 'android/app/src/main/AndroidManifest.xml').getroot()
android = '{http://schemas.android.com/apk/res/android}'
assert manifest.find('application').get(android + 'usesCleartextTraffic') == 'true'

network = ET.parse(root / 'android/app/src/main/res/xml/network_security_config.xml').getroot()
assert network.find('base-config').get('cleartextTrafficPermitted') == 'true'

kotlin = (root / 'android/app/src/main/java/com/quremed/solvia/MainActivity.kt').read_text()
assert 'if (scheme == "http")' in kotlin
assert 'require(isPrivateIpv4(host))' in kotlin
assert 'scheme == "http" && isPrivateIpv4(host) -> 8765' in kotlin
assert 'scheme == "https" && isPrivateIpv4(host) -> 8443' in kotlin
assert 'json.optString("http_url")' in kotlin
assert 'json.optString("https_url")' in kotlin
assert 'Підключити локально' in kotlin
assert 'Для VPS та інтернету використовуйте HTTPS' in kotlin

linux_service = (root / 'deploy/lemvori-care/lemvori-care.service').read_text()
assert '--port 8443' in linux_service
assert '--cert /etc/lemvori-care/tls/server.crt' in linux_service
assert '--key /etc/lemvori-care/tls/server.key' in linux_service
assert '--port 8765' not in linux_service
assert 'User=lemvori-care' in linux_service
print('Android connection checks and Linux HTTPS-only service configuration passed')
