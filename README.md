# Lemvori Care 3.13 · build 182046

Linux Qt Native `3.14.1+182052`, API `3.14.1`, Android versionCode `182046`. Дивіться [інструкцію для Linux](delivery/linux/ПОЧАТОК.md).
Деталі змін і встановлення: [випуск 3.13](docs/RELEASE-3.13.md).
Для пілоту Qt Native з Linux-сервером дивіться [встановлення, активацію і профіль закладу](docs/LEMVORI-CARE-ADMIN-GUIDE.md).

# Lemvori Care 3.1.2

Єдина версія сервера, Windows, Linux, Server Console та Android. Android versionCode: 182046; встановлюйте APK з тим самим підписом поверх попереднього. Деталі: [версія 3.0](docs/RELEASE-3.0.md), [TV-табло для Smart TV](docs/TV-DISPLAY.md).

## Можливості Lemvori Care

Lemvori Care — робоча система реабілітаційно-психологічного центру від LemvoriLab. Реєстратура веде прийоми на ПК, а психолог працює зі своєю зміною в Android. Сервер підтримує [локальне або VPS-підключення](docs/CENTER-ACCESS.md), а [Server Console](docs/SERVER-CONSOLE-RESTORE.md) керує резервним копіюванням і відновленням PostgreSQL.

## Linux-сервер + робочі ПК

Основний варіант встановлення: **Ubuntu 24.04 / elementary OS 8 x86_64 → Windows-клієнти та Android у LAN**. Покроково: [docs/LINUX.md](docs/LINUX.md).

- Linux artifact: **Lemvori-Care-3.1.2-Linux-x64-installer**. Розпакуйте tar.gz, запустіть `sudo bash install.sh`. Інсталятор ставить сервер і окремий пункт **Lemvori Care** у меню Linux.
- Windows artifact: **Lemvori-Care-3.1.2-Setup-EXE**. Виберіть «Робоче місце — підключення до Linux-сервера», укажіть HTTPS-адресу та імпортуйте CA сервера.
- Сервер: C++20, PostgreSQL, HTTPS/8443, systemd, щоденні резервні копії.
- Linux Admin: окремий desktop launcher з ізольованим вікном браузера, автоматичною перевіркою локального API та імпортом локального CA у NSS-сховище користувача.
- Linux updater: `sudo solvia-admin check-update` / `sudo solvia-admin update` або вкладка оновлень у Lemvori Care Server Console; оновлення береться з перевіреного GitHub Release зі SHA-256 і pre-update backup.
- Windows: Win32/WebView2 + React, без PostgreSQL на клієнтському ПК.
- Android: окремий Kotlin-клієнт тієї самої бази через API.
- Старий режим Windows-сервера залишається додатковим варіантом інсталятора; він не потрібен для Linux.

На Linux немає залежності від Windows Task Scheduler або Caddy. Збірка перевіряє встановлення, HTTPS-вхід, Linux Admin launcher, системний CA, admin-only діагностику БД, backup/restore, повторне встановлення та основний сценарій із розмежуванням доступів.

## Нове в SOLVIA 2.2

- **Контроль завантаження психологів:** активні пацієнти, консультації сьогодні/за тиждень, відміни, середня тривалість і вільні години поточного дня.
- **Супервізії:** керівник/адміністратор планує супервізію; психолог додає деідентифікований опис випадку; керівник фіксує рекомендації та завершення.
- **Документи та згоди:** інформована згода, обробка персональних даних, правила центру, сімейна консультація, відмова від послуги та інші документи. Підпис можна поставити пальцем/стилусом; підписаний запис зберігається в картці й має друковану PDF-версію.
- **Направлення:** джерело первинного звернення та подальші направлення до психіатра, невролога, реабілітації, соціального працівника тощо зі статусами.
- **Курси та архів:** один профіль пацієнта з окремими курсами. Завершення курсу архівує картку; повторне звернення відкриває новий курс без втрати попередньої історії.
- **Аналітика керівника:** активні/архівні пацієнти, курси, консультації, тривалість, неявки, документи, направлення, супервізії, категорії та джерела звернення без приватних текстів консультацій.

## Ролі

**Адміністратор** має desktop-доступ до керування системою, працівниками, кабінетами, календарем, пацієнтами, статистикою, записами консультацій психологів, звітами за зміну та audit log. У розділі «Команда центру» він створює працівників, задає ролі, змінює роль, вмикає/вимикає доступ і скидає пароль. Останнього активного адміністратора вимкнути або понизити в ролі не можна.

**Реєстратура** працює переважно на ПК: створює пацієнтів і сім’ї, веде календар, записує до психолога, переносить/скасовує записи. Реєстратура не отримує приватні нотатки психологів.

**Психолог** працює переважно з Android-планшета/телефона: бачить власний календар, лише своїх пацієнтів, картку пацієнта, консультації, нотатки, цілі, план наступної зустрічі, домашні завдання та анкети. Наприкінці зміни заповнює підсумковий звіт; кількість проведених консультацій підтягується автоматично.

**Керівник центру** бачить агреговану статистику без приватних психологічних записів.

## Android

GitHub Actions створює artifact **Lemvori-Care-3.13.0-build-182046-Android-test-APK**.

Перший запуск:

1. У Server Console відкрийте «Налаштування сервера» → «Підключення» та збережіть локальний або VPS-профіль.
2. Для DNS-адреси завантажте «Файл для Android / ПК». Для локального HTTPS завантажте «Файл для Wi-Fi центру» й підключіть телефон до мережі центру.
3. Якщо сервер використовує локальний CA, встановіть його сертифікат на телефон. Відкрийте файл у Lemvori Care та увійдіть обліковим записом психолога. Адреса збережеться після перевірки сервера.
4. Дозвольте сповіщення для нових прийомів і подій зміни.

На відкритій зміні Android показує активні консультації та архів. Якщо зв’язок зникає, чернетки залишаються в зашифрованому сховищі телефона. Деталі — у [налаштуваннях підключення](docs/CENTER-ACCESS.md).

## Головний сценарій

Реєстратор створює пацієнта → записує його до психолога → психолог у Android бачить запис → відкриває картку → додає консультацію та приватну нотатку → керівник бачить збільшення агрегованої статистики.

Записи консультацій доступні психологу-власнику та адміністратору в режимі контролю. Реєстратура і керівник центру не отримують текстів консультацій через API.

## Безпека

- PBKDF2-HMAC-SHA256, 600 000 ітерацій, випадкова сіль.
- Bearer-сесії на 8 годин; токени в БД зберігаються як SHA-256.
- RBAC перевіряється C++ сервером, а не лише React-інтерфейсом.
- Психолог додатково обмежений призначеними йому пацієнтами.
- PostgreSQL не доступний з LAN.
- У LAN для SOLVIA відкритий лише HTTPS/8443 для локальної підмережі; RehaFlow може окремо працювати на 443.
- Android не має bypass TLS.
- Audit log не містить текстів консультацій. Самі консультації та звіти за зміну зберігаються в PostgreSQL і доступні адміністратору за роллю.

Для реального центру додатково потрібні BitLocker/шифрування диска серверного ПК, регулярні резервні копії PostgreSQL, окремі Windows-акаунти та внутрішня політика доступу.

## Розробка

Для Windows build потрібні Visual Studio 2022 C++, CMake, vcpkg, Node.js 22 та WebView2 SDK. Сервер використовує `libpq`, OpenSSL, cpp-httplib і nlohmann-json.

React:

```powershell
npm --prefix frontend install
npm --prefix frontend run build
```

Windows:

```powershell
cmake -S . -B build -A x64 -DCMAKE_TOOLCHAIN_FILE=C:/vcpkg/scripts/buildsystems/vcpkg.cmake -DVCPKG_TARGET_TRIPLET=x64-windows-solvia -DVCPKG_OVERLAY_TRIPLETS=cmake/triplets
cmake --build build --config Release --parallel
```

Android:

```bash
cd android
gradle :app:assembleDebug
```

Деталі доступів і мережі — [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md). Приймальні сценарії — [docs/ACCEPTANCE.md](docs/ACCEPTANCE.md).


## Межі готовності

Наявний робочий сценарій та перелік реалізованих модулів описано в [LINUX.md](docs/LINUX.md). Оплати, зовнішні нагадування, повний кабінет пацієнта й RehaFlow потребують окремої реалізації. Існуючі дані Windows не переносяться автоматично на Linux.


## SOLVIA 2.2 operational settings and releases

Administrators configure working hours/weekdays, slot step, default consultation duration and session lifetime. All accounts can change their own password; this revokes existing sessions. Windows/Linux also offer reduced animations and compact lists. Android now handles expired sessions by HTTP status, snapshots logout credentials, exposes settings, supervision and a director statistics view.

Production releases are tested across all three platforms and created as drafts, with permanent Android signing required. See [Release and delivery guide](docs/RELEASES.md). No published GitHub release exists until its draft is reviewed and published.
