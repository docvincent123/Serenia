# Lemvori Care — 3.13.0

Медична інформаційна система LemvoriLab для реабілітаційних і психологічних центрів. Основні робочі місця — **Qt 6 / QML / C++20** (Linux та Windows), мобільний клієнт — **Kotlin / Android**. Незалежний сервер C++20 працює з PostgreSQL через HTTPS (8443), без браузерного рушія на робочих ПК.

## Компоненти

| Шлях | Призначення |
|---|---|
| `native/linux/` | Qt Native: реєстратура, адміністрація, клінічні робочі місця |
| `android/` | Android Kotlin |
| `src/server/` | HTTPS API, PostgreSQL, кіоск та анкети |
| `deploy/lemvori-care/` | Linux-сервер, TLS, резервні копії та відновлення |
| `publisher/` | Lemvori Control — підписування ліцензій |
| `tv-display/` | Окремий браузерний екран виклику пацієнтів, не desktop-клієнт |

## Запуск і збірка

- Сервер на Ubuntu 24.04: `sudo bash deploy/lemvori-care/install.sh`. Перед встановленням на робочий сервер прочитайте [інструкцію адміністратора](docs/LEMVORI-CARE-ADMIN-GUIDE.md).
- Qt Native: `cmake -S native/linux -B build/native-linux -DCMAKE_BUILD_TYPE=Release`, потім `cmake --build build/native-linux --parallel 2`. Пакет DEB: `bash native/linux/package-deb.sh`.
- Android: `cd android && gradle :app:assembleDebug`. Для production потрібний чинний ключ підпису.
- Збірки і тести: [GitHub Actions](../../actions). Windows використовує Qt Native installer, а не WebView2.

## Сумісність і безпека

Старі ідентифікатори пакета Android, формат конфігурації підключення, імена змінних оточення та системних пакетів залишаються для сумісності з установленими версіями. Їх не слід змінювати без окремої міграції. Публічні й приватні ключі видавця не взаємозамінні. Не вимикайте TLS або перевірку ліцензії. Використовуйте синтетичні дані до приймальних тестів і перевірки відновлення резервної копії.

Старі desktop-клієнти та їхні інсталятори вилучені з поточної гілки. Їхня історія залишається в Git. Історичні документи та окремий компанійний моніторинг не є частиною робочих місць.
