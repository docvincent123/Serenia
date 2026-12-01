# Lemvori Care TV

Окремий браузерний екран виклику пацієнтів; не є робочим місцем персоналу. Збірка: `npm ci && npm run build`. Для розміщення на C++ API передайте `--ui /absolute/path/to/tv-display/dist` під час запуску сервера. Лише табло використовує React; Qt Native і Kotlin не потребують Node.js під час роботи.

Для штатної systemd-служби розпакуйте тільки зібраний `dist` (не вихідний код) у `/opt/lemvori-care/tv-ui`, залишивши `tv/index.html` і `assets/` усередині, та виконайте `sudo systemctl restart lemvori-care`. Не розміщуйте в цій папці жодних конфіденційних файлів.
