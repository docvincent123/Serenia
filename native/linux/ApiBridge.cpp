#include "ApiBridge.h"
#include "CarePdf.h"
#include <algorithm>
#include <stdexcept>
#include <memory>
#include <QBuffer>
#include <QCryptographicHash>
#include <QImageReader>
#include <QImage>
#include <QPdfWriter>
#include <QPainter>
#include <QTextDocument>
#include <QDesktopServices>
#include <QClipboard>
#include <QGuiApplication>
#include <QDate>
#include <QDateTime>
#include <QLocale>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QHostInfo>
#include <QProcess>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonParseError>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QRegularExpression>
#include <QSaveFile>
#include <QSet>
#include <QSettings>
#include <QTimer>
#include <QSysInfo>
#include <QTime>
#include <QUrl>
#include <QUrlQuery>
#include <QUuid>

ApiBridge::ApiBridge(bool adminEdition, QObject *parent) : QObject(parent), adminEdition_(adminEdition) {
    QSettings settings;
    // Company rename must retain the center URL and pinned identity on upgrade.
    if (!settings.contains("server/url")) {
        // Preserve the pre-rename Qt application profile and the older QureMed profile.
        const QList<QPair<QString,QString>> oldProfiles{
            {QStringLiteral("LemvoriLab"),QStringLiteral("SOLVIA")},
            {QStringLiteral("QureMed"),QStringLiteral("SOLVIA")}
        };
        for (const auto &profile: oldProfiles) {
            QSettings legacy(profile.first,profile.second);
            if (!legacy.contains("server/url")) continue;
            settings.setValue("server/url",legacy.value("server/url"));
            settings.setValue("server/identity",legacy.value("server/identity"));
            settings.sync(); break;
        }
    }
    workstationCode_=settings.value("device/workstation").toString();
    if (!QRegularExpression("^[a-f0-9]{32}$").match(workstationCode_).hasMatch()) {
        workstationCode_=QUuid::createUuid().toRfc4122().toHex();
        settings.setValue("device/workstation",workstationCode_);
    }
    origin_ = settings.value("server/url", "https://localhost:8443").toString();
    pinnedId_ = settings.value("server/identity").toString();
}

void ApiBridge::issue(const QString &message) {
    working_ = false;
    error_ = message;
    notice_.clear();
    emit stateChanged();
}

void ApiBridge::notify(const QString &message) {
    error_.clear();
    notice_ = message;
    emit stateChanged();
}

void ApiBridge::clearSession() {
    accountId_ = 0;
    findPatientMatches({}, {}, {});
    loadWaitingSuggestions(0);
    overdueHandover_.clear();
    draftStore_.close(); draftIndex_.clear(); draftUnlocking_ = false;
    emit clinicalDraftsChanged();
    shiftArchiveAccess_=false;
    shiftCompletion_.clear(); emit shiftCompletionChanged();
    intakeRequests_.clear(); intakeServices_.clear(); intakeKey_.clear(); intakeService_.clear();
    clinicalAppointment_=0; clinicalPatient_=0; clinicalKey_.clear();
    clearLicenseFeedback();
    ++updatesGeneration_; clientUpdate_.clear(); updateReleases_.clear(); updateDevices_.clear();
    updatesLoading_ = false; updatesError_.clear(); emit updatesChanged();
    consentPolicy_.clear(); centerConfiguration_.clear(); licenseStatus_.clear(); subscription_.clear(); centerModules_.clear(); registrationSnapshot_.clear(); registrationReference_.clear(); emit configurationChanged();
    ++workspaceGeneration_; ++recordGeneration_; ++detailGeneration_;
    detailRecord_.clear(); emit detailChanged();
    visitsInitialized_ = false;
    clearPatientOrders(); kioskCredential_.clear(); staffChoices_.clear();
    patientTimeline_.clear(); patientNextVisit_.clear(); patientNextVisitKnown_ = false;
    workspaceRows_.clear(); familyOptions_.clear(); documentTemplates_.clear(); rehabilitationGoals_.clear(); workspaceDetails_.clear(); patientRecord_.clear();
    workspaceSection_.clear(); workspaceError_.clear(); workspaceLoading_ = false;
    mutationBody_ = {}; mutationKey_.clear();
    emit workspaceChanged(); emit patientRecordChanged();
    ++sessionGeneration_;
    ++refreshGeneration_;
    refreshPending_ = 0; collectingRefresh_ = false; refreshQueued_ = false;
    ++patientGeneration_;
    ++adminGeneration_;
    ++slotsGeneration_;
    ++calendarGeneration_;
    adminRows_.clear(); adminDetails_.clear(); adminSection_.clear(); dischargeRows_.clear(); serviceChoices_.clear();
    loadingSlots_ = false; slots_.clear(); slotError_.clear();
    pendingBooking_ = {}; bookingKey_.clear();
    emit slotsChanged();
    token_.clear();
    name_.clear();
    role_.clear();
    blockedModules_.clear();
    working_ = false;
    shift_.clear(); overview_.clear(); system_.clear(); visits_.clear();
    calendarDate_.clear();
    patients_.clear(); appointments_.clear(); roster_.clear();
    patientQuery_.clear(); patientPage_ = 1; patientTotal_ = 0; patientsLoading_ = false;
    psychologists_.clear(); rooms_.clear();
    rosterSupported_ = false;
    rosterConfigured_ = false;
    rosterDate_.clear();
    emit bookingOptionsChanged();
    emit stateChanged();
    emit dataChanged();
}

void ApiBridge::request(const QByteArray &method, const QString &path,
                        const QJsonObject &body, Callback completed, bool quiet,
                        std::function<void(const QString &)> failed) {
    if (!origin_.startsWith("https://")) {
        if (!quiet) issue("Спочатку підключіть HTTPS-сервер Lemvori Care.");
        return;
    }
    // All paths are application-owned. Only already encoded search terms are appended.
    QNetworkRequest req(QUrl(origin_ + path));
    req.setHeader(QNetworkRequest::ContentTypeHeader, "application/json");
    req.setRawHeader("Accept", "application/json");
    req.setTransferTimeout(path == "/api/mobile-update" || path == "/api/desktop-updates" ? 120000 : 15000);
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute,
                     QNetworkRequest::ManualRedirectPolicy);
    if (!token_.isEmpty())
        req.setRawHeader("Authorization", QByteArray("Bearer ") + token_.toUtf8());
    QNetworkReply *reply = nullptr;
    if (method == "GET") reply = network_.get(req);
    else if (method == "POST") reply = network_.post(req, QJsonDocument(body).toJson(QJsonDocument::Compact));
    else if (method == "PATCH") reply = network_.sendCustomRequest(
        req, "PATCH", QJsonDocument(body).toJson(QJsonDocument::Compact));
    else if (method == "DELETE") reply = body.isEmpty() ? network_.deleteResource(req) :
        network_.sendCustomRequest(req, "DELETE", QJsonDocument(body).toJson(QJsonDocument::Compact));
    if (!reply) {
        if (!quiet) issue("Невідомий метод запиту.");
        return;
    }
    const int generation = sessionGeneration_;
    const bool refreshRequest = collectingRefresh_;
    const int refreshBatch = refreshGeneration_;
    if (refreshRequest) ++refreshPending_;
    const bool ownsWork = method != "GET" || (path == "/api/me" && role_.isEmpty()) || (path == "/api/health" && !connected_);
    connect(reply, &QNetworkReply::finished, this,
            [this, reply, generation, path, quiet, ownsWork, completed = std::move(completed), failed = std::move(failed)]() mutable {
        const auto bytes = reply->readAll();
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const auto networkError = reply->error();
        const QString networkDetails = reply->errorString();
        reply->deleteLater();
        if (generation != sessionGeneration_) return; // logout/server switch won the race
        const bool reachable = status > 0;
        if (online_ != reachable) { online_ = reachable; emit stateChanged(); }
        const auto reportFailure = [this, ownsWork](const QString &why) {
            if (ownsWork) issue(why);
            else { error_ = why; notice_.clear(); emit stateChanged(); }
        };
        QJsonParseError parse{};
        const auto document = QJsonDocument::fromJson(bytes, &parse);
        const QJsonValue value = document.isArray()
            ? QJsonValue(document.array()) : QJsonValue(document.object());
        if (networkError != QNetworkReply::NoError || status < 200 || status >= 300) {
            // Not every deployed server has the optional roster endpoint yet.
            if (status == 404 && path.startsWith("/api/shift-psychologists")) {
                completed(QJsonValue());
                return;
            }
            if (status == 404 && path == "/api/subscription" && !ownsWork) {
                completed(QJsonObject{{"state", "unsupported"}});
                return;
            }
            QString why = document.isObject()
                ? document.object().value("error").toString() : QString();
            if (why.isEmpty()) why = networkError == QNetworkReply::NoError
                ? QString("Помилка сервера HTTP %1").arg(status)
                : networkDetails;
            if (status == 401 && path != "/api/login") {
                clearSession();
                issue("Сеанс завершився. Увійдіть повторно.");
                return;
            }
            if (failed) failed(why);
            if (!quiet) reportFailure(why);
            return;
        }
        if (parse.error != QJsonParseError::NoError || (!document.isArray() && !document.isObject())) {
            const QString why = "Сервер повернув некоректну відповідь.";
            if (failed) failed(why);
            if (!quiet) reportFailure(why);
            return;
        }
        completed(value);
    });
    // This slot runs after response processing, including failure and logout paths.
    if (refreshRequest) connect(reply, &QNetworkReply::finished, this,
        [this, refreshBatch] { finishRefreshRequest(refreshBatch); });
}

void ApiBridge::finishRefreshRequest(int generation) {
    if (generation != refreshGeneration_) return;
    if (--refreshPending_ != 0 || !refreshQueued_) return;
    const int session = sessionGeneration_;
    QTimer::singleShot(0, this, [this, session] {
        if (session == sessionGeneration_ && refreshPending_ == 0 && refreshQueued_) {
            refreshQueued_ = false;
            refresh();
        }
    });
}

void ApiBridge::configureServer(const QString &value) {
    if (authenticated() || working_) return;
    connectServer(value, {});
}

void ApiBridge::forgetServerBinding() {
    if (authenticated() || working_) return;
    // An explicit, UI-confirmed recovery action after replacing the server database.
    // Keep certificate verification enabled; never automatically trust a changed server ID.
    QSettings settings;
    settings.remove("server/identity");
    settings.sync();
    pinnedId_.clear();
    connected_ = false;
    notify("Попередню прив'язку скинуто. Перевірте сертифікат та підключіть центр знову.");
}

void ApiBridge::verifySavedServer() {
    if (authenticated() || working_ || connected_ || pinnedId_.isEmpty()) return;
    connectServer(origin_, pinnedId_);
}

void ApiBridge::importProfile(const QUrl &url) {
    if (authenticated() || working_) return;
    QFile file(url.toLocalFile());
    if (!file.open(QIODevice::ReadOnly) || file.size() > 65536)
        return issue("Не вдалося відкрити файл підключення центру.");
    const auto profile = QJsonDocument::fromJson(file.read(65537)).object();
    const int version = profile.value("version").toInt();
    const QString id = profile.value("server_id").toString();
    if (profile.value("format").toString() != "quremed.solvia.mobile" || (version != 1 && version != 2) ||
        ((version == 2 || !id.isEmpty()) && !QRegularExpression("^[0-9a-f]{64}$").match(id).hasMatch()))
        return issue("Некоректний файл підключення центру.");
    const QString address = profile.value("https_url").toString(profile.value("api_url").toString());
    connectServer(address, id);
}

void ApiBridge::connectServer(const QString &value, const QString &expectedId) {
    const QString input = value.trimmed();
    QUrl url(input, QUrl::StrictMode);
    const bool valid = url.isValid() && url.scheme() == "https" && !url.host().isEmpty()
        && url.userInfo().isEmpty() && (url.path().isEmpty() || url.path() == "/")
        && !url.hasQuery() && !url.hasFragment() && url.port(-1) <= 65535
        && url.port(-1) != 0 && !input.contains(QRegularExpression("[\\s\\x00-\\x1F]"));
    if (!valid) {
        issue("Вкажіть правильну HTTPS-адресу сервера, наприклад https://192.168.1.10:8443");
        return;
    }
    const QString normalized = QString("https://%1%2").arg(
        url.host().contains(':') ? "[" + url.host().toLower() + "]" : url.host().toLower(),
        url.port(-1) < 0 || url.port() == 443 ? "" : ":" + QString::number(url.port()));
    clearSession();
    origin_ = normalized;
    connected_ = false;
    working_ = true;
    error_.clear();
    notice_ = "Перевіряємо сервер та TLS-сертифікат…";
    emit stateChanged();
    QSettings settings;
    const QString storedId = origin_ == settings.value("server/url").toString()
        ? settings.value("server/identity").toString() : QString();
    request("GET", "/api/health", {}, [this, storedId, expectedId](const QJsonValue &json) {
        const auto health = json.toObject();
        const QString id = health.value("server_id").toString();
        if (!health.value("ok").toBool() || id.isEmpty()) {
            issue("Сервер не підтвердив свою ідентичність.");
            return;
        }
        if ((!storedId.isEmpty() && storedId != id) || (!expectedId.isEmpty() && expectedId != id)) {
            issue("Ідентифікатор сервера змінився. Не підключайтеся до невідомого центру.");
            return;
        }
        QSettings settings;
        settings.setValue("server/url", origin_);
        settings.setValue("server/identity", id);
        pinnedId_ = id;
        connected_ = true;
        working_ = false;
        notify("Сервер Lemvori Care підтверджено. Увійдіть до свого кабінету.");
    });
}

void ApiBridge::login(const QString &username, const QString &password) {
    if (authenticated() || working_) return;
    if (username.trimmed().isEmpty() || password.isEmpty()) {
        issue("Вкажіть логін та пароль.");
        return;
    }
    if (!connected_) {
        issue("Спочатку підтвердьте HTTPS-підключення до сервера.");
        return;
    }
    working_ = true;
    error_.clear();
    emit stateChanged();
    QJsonObject body{{"login",username.trimmed()}, {"password",password},
                     {"platform","Desktop"}, {"device_id",workstationCode_}, {"device_name", QSysInfo::prettyProductName()}};
    request("POST", "/api/login", body, [this](const QJsonValue &json) {
        const QString token = json.toObject().value("token").toString();
        if (token.isEmpty()) {
            issue("Сервер не повернув сеанс входу.");
            return;
        }
        token_ = token;
        request("GET", "/api/me", {}, [this](const QJsonValue &profile) {
            const auto data = profile.toObject();
            const QString accountRole = data.value("role").toString();
            if ((adminEdition_ && accountRole != "admin") ||
                (!adminEdition_ && accountRole != "reception" && accountRole != "director" && accountRole != "psychologist")) {
                logout();
                if (adminEdition_) issue("Lemvori Care Admin доступна лише адміністраторам.");
                else issue("Для облікового запису адміністратора відкрийте Lemvori Care Admin.");
                return;
            }
            role_ = accountRole;
            accountId_ = data.value("id").toInt();
            shiftArchiveAccess_ = data.value("shift_archive_access").toBool();
            name_ = data.value("name").toString();
            working_ = false;
            notify(QString()); // Welcome belongs to the home page, not the global status banner.
            refresh();
            unlockClinicalDrafts();
        });
    });
}

QNetworkReply *ApiBridge::sendLogout(int timeout) {
    if (token_.isEmpty()) return nullptr;
    QNetworkRequest request(QUrl(origin_ + "/api/logout"));
    request.setHeader(QNetworkRequest::ContentTypeHeader, "application/json");
    request.setRawHeader("Authorization", "Bearer " + token_.toUtf8());
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
    request.setTransferTimeout(timeout);
    auto *reply = network_.post(request, QByteArray("{}"));
    connect(reply, &QNetworkReply::finished, reply, &QObject::deleteLater);
    return reply;
}

void ApiBridge::logout() {
    sendLogout(15000);
    clearSession();
    notify("Ви вийшли із системи.");
}

void ApiBridge::logoutAndExit() {
    auto *reply = sendLogout(1500);
    clearSession();
    if (!reply) { emit exitReady(); return; }
    connect(reply, &QNetworkReply::finished, this, &ApiBridge::exitReady);
}

void ApiBridge::getShift(int generation) {
    request("GET", "/api/shift-day", {}, [this,generation](const QJsonValue &v){
        if (generation != refreshGeneration_) return;
        const auto next = v.toObject().toVariantMap();
        if (shift_ == next) return;
        shift_ = next;
        emit dataChanged();
    }, true);
}
void ApiBridge::getOverview(int generation) {
    request("GET", role_ == "director" ? "/api/stats" : "/api/workday/home", {}, [this,generation](const QJsonValue &v){
        if (generation != refreshGeneration_) return;
        lastRefresh_ = QTime::currentTime().toString("HH:mm:ss"); emit stateChanged();
        const auto next = v.toObject().toVariantMap();
        if (overview_ == next) return;
        overview_ = next;
        emit dataChanged();
    }, true);
}
void ApiBridge::getVisits(int generation) {
    request("GET", role_ == "psychologist" ? "/api/clinical/desktop-visits" : "/api/shift-workspace", {}, [this,generation](const QJsonValue &v){
        if (generation != refreshGeneration_) return;
        const auto next = v.toArray().toVariantList();
        const bool announce = visitsInitialized_ && error_.isEmpty() && !working_;
        visitsInitialized_ = true;
        if (visits_ == next) return;
        if (announce) {
            const auto visitKey = [](const QVariantMap &row) {
                return row.value("appointment_id").toString() + "/" + row.value("patient_id").toString();
            };
            QSet<QString> previous;
            for (const auto &item : std::as_const(visits_)) {
                const auto row = item.toMap();
                if (row.value("kiosk_arrival").toBool()) previous.insert(visitKey(row));
            }
            int arrived = 0;
            for (const auto &item : next) {
                const auto row = item.toMap();
                if (row.value("kiosk_arrival").toBool() && !previous.contains(visitKey(row))) ++arrived;
            }
            if (arrived == 1) notify("Пацієнт відмітив прибуття в Lemvori Kiosk.");
            else if (arrived > 1) notify("Нові прибуття через Lemvori Kiosk: " + QString::number(arrived));
        }
        visits_ = next;
        emit dataChanged();
    }, true);
}
void ApiBridge::getAppointments(int generation) {
    const QString day = calendarDate_.isEmpty() ? QDate::currentDate().toString(Qt::ISODate) : calendarDate_;
    request("GET", "/api/appointments?date=" + day, {}, [this,generation](const QJsonValue &v){
        if (generation != calendarGeneration_) return;
        const auto next = v.toArray().toVariantList();
        if (appointments_ == next) return;
        appointments_ = next;
        emit dataChanged();
    }, true);
}
void ApiBridge::getMeta(int generation) {
    request("GET", "/api/meta", {}, [this,generation](const QJsonValue &v){
        if (generation != refreshGeneration_) return;
        const auto value = v.toObject();
        const auto people = value.value("psychologists").toArray().toVariantList();
        const auto rooms = value.value("rooms").toArray().toVariantList();
        if (people == psychologists_ && rooms == rooms_) return;
        psychologists_ = people;
        rooms_ = rooms;
        emit bookingOptionsChanged();
    }, true);
}
void ApiBridge::getRoster(int generation) {
    request("GET", "/api/shift-psychologists", {}, [this,generation](const QJsonValue &v){
        if (generation != refreshGeneration_) return;
        const auto previousBookingOptions = bookingPsychologists();
        const auto previousRoster = roster_;
        const auto previousDate = rosterDate_;
        const bool previousSupported = rosterSupported_, previousConfigured = rosterConfigured_;
        rosterSupported_ = v.isObject();
        rosterConfigured_ = v.toObject().value("configured").toBool(false)
            && v.toObject().value("shift_open").toBool(false);
        rosterDate_ = v.toObject().value("date").toString();
        roster_ = v.toObject().value("psychologists").toArray().toVariantList();
        if (previousBookingOptions != bookingPsychologists()) emit bookingOptionsChanged();
        if (previousRoster != roster_ || previousDate != rosterDate_ ||
            previousSupported != rosterSupported_ || previousConfigured != rosterConfigured_) emit dataChanged();
    }, true);
}
void ApiBridge::getSystem(int generation) {
    request("GET", "/api/admin/system", {}, [this,generation](const QJsonValue &v){
        if (generation != refreshGeneration_) return;
        const auto next = v.toObject().toVariantMap();
        if (system_ == next) return;
        system_ = next;
        emit dataChanged();
    }, true);
}
void ApiBridge::checkServer() {
    request("GET","/api/health",{},[this](const QJsonValue &v){
        const auto health=v.toObject();
        if (!health.value("ok").toBool() || health.value("server_id").toString()!=pinnedId_) {
            issue("Сервер не підтвердив відомий ідентифікатор Lemvori Care.");
            return;
        }
        notify("HTTPS-з'єднання та сервер перевірено.");
    });
}
bool ApiBridge::moduleEnabled(const QString &module) const {
    return role_ == "admin" || !blockedModules_.contains(module);
}

void ApiBridge::refresh() {
    if (!authenticated()) return;
    // Keep the active snapshot valid on slow LANs. Navigation/mutations request
    // one follow-up snapshot rather than invalidating replies already in flight.
    if (refreshPending_ > 0) { refreshQueued_ = true; return; }
    refreshQueued_ = false;
    collectingRefresh_ = true;
    const int generation = ++refreshGeneration_;
    if (role_ != "admin") {
        request("GET", "/api/my-module-permissions", {}, [this,generation](const QJsonValue &response) {
            if (generation != refreshGeneration_) return;
            QStringList next;
            for (const auto &item : response.toObject().value("blocked_modules").toArray()) {
                if (item.isString()) next.append(item.toString());
            }
            if (next != blockedModules_) {
                blockedModules_ = next;
                if (role_ == "psychologist" && blockedModules_.contains("clinical")) {
                    draftStore_.close();
                    draftIndex_.clear();
                    emit clinicalDraftsChanged();
                }
                emit dataChanged();
            }
        }, true);
    }
    if (centerModules_.isEmpty()) loadCenterConfiguration();
    getShift(generation);
    getMeta(generation);
    if (role_ == "admin" || role_ == "reception") {
        getOverview(generation);
        getVisits(generation);
        getAppointments(++calendarGeneration_);
    } else {
        getOverview(generation);
        if (role_ == "psychologist") getVisits(generation);
        if (role_ == "director" && moduleEnabled("documents")) loadDischarges();
        if (role_ == "director" && moduleEnabled("appointments")) {
            request("GET", "/api/operations/handover-overdue", {}, [this,generation](const QJsonValue &value) {
                if (generation != refreshGeneration_) return;
                overdueHandover_ = value.toArray().toVariantList();
                emit dataChanged();
            }, true);
        }
    }
    if (role_ != "psychologist") getRoster(generation);
    if (role_ == "admin") getSystem(generation);
    collectingRefresh_ = false;
    emit stateChanged();
}
void ApiBridge::findPatientMatches(const QString &name, const QString &dob, const QString &phone) {
    const int generation = ++matchGeneration_;
    if (!patientMatches_.isEmpty()) { patientMatches_.clear(); emit patientMatchesChanged(); }
    if (!canWrite() || name.trimmed().isEmpty() || !QDate::fromString(dob, Qt::ISODate).isValid()) return;
    QUrlQuery query;
    query.addQueryItem("name", name.trimmed());
    query.addQueryItem("dob", dob);
    query.addQueryItem("phone", phone.trimmed());
    request("GET", "/api/patients/possible-matches?" + query.toString(QUrl::FullyEncoded), {}, [this,generation](const QJsonValue &value) {
        if (generation != matchGeneration_) return;
        patientMatches_ = value.toArray().toVariantList();
        emit patientMatchesChanged();
    }, true);
}

void ApiBridge::loadWaitingSuggestions(int appointment) {
    const int generation = ++waitingSuggestionGeneration_;
    waitingSuggestions_.clear();
    waitingSuggestionsError_.clear();
    waitingSuggestionsLoading_ = appointment > 0 && workspaceAllowed("waiting");
    emit waitingSuggestionsChanged();
    if (!waitingSuggestionsLoading_) return;
    request("GET", "/api/waiting-list?cancelled_appointment=" + QString::number(appointment),
        {}, [this,generation](const QJsonValue &value) {
            if (generation != waitingSuggestionGeneration_) return;
            waitingSuggestions_ = value.toArray().toVariantList();
            waitingSuggestionsLoading_ = false;
            emit waitingSuggestionsChanged();
        }, true, [this,generation](const QString &reason) {
            if (generation != waitingSuggestionGeneration_) return;
            waitingSuggestionsError_ = reason;
            waitingSuggestionsLoading_ = false;
            emit waitingSuggestionsChanged();
        });
}

void ApiBridge::searchPatients(const QString &text) {
    if (!workspaceAllowed("patient")) return;
    patientQuery_ = text.trimmed();
    patientPage_ = 1;
    patientTotal_ = 0;
    loadPatientPage(1);
}

void ApiBridge::loadPatientPage(int page) {
    if (!workspaceAllowed("patient") || page < 1 ||
        (patientTotal_ > 0 && page > 1 && (page - 1) * 25 >= patientTotal_)) return;
    const int generation = ++patientGeneration_;
    patientsLoading_ = true;
    patients_.clear();
    emit dataChanged();
    const QString path = QString("/api/patient-directory?page=%1&page_size=25&q=").arg(page)
        + QString::fromUtf8(QUrl::toPercentEncoding(patientQuery_));
    request("GET", path, {}, [this,generation](const QJsonValue &v) {
        if (generation != patientGeneration_) return;
        const auto response = v.toObject();
        patients_ = response.value("items").toArray().toVariantList();
        patientPage_ = response.value("page").toInt(1);
        patientTotal_ = response.value("total").toInt(0);
        patientsLoading_ = false;
        emit dataChanged();
    }, true, [this,generation](const QString &reason) {
        if (generation != patientGeneration_) return;
        patientsLoading_ = false;
        issue("Не вдалося завантажити пацієнтів: " + reason);
        emit dataChanged();
    });
}
QVariantList ApiBridge::bookingPsychologists() const {
    if (!rosterSupported_ || !rosterConfigured_ ||
        rosterDate_ != QDate::currentDate().toString(Qt::ISODate))
        return psychologists_;
    QVariantList filtered;
    for (const auto &candidate : psychologists_) {
        const int id = candidate.toMap().value("id").toInt();
        for (const auto &entry : roster_) {
            const auto person = entry.toMap();
            if (person.value("id").toInt() == id && person.value("on_shift").toBool()) {
                filtered.append(candidate);
                break;
            }
        }
    }
    return filtered;
}
bool ApiBridge::psychologistBookable(int id, const QString &date) const {
    if (id<=0) return false;
    if (!rosterSupported_ || !rosterConfigured_ ||
        rosterDate_!=date || date!=QDate::currentDate().toString(Qt::ISODate))
        return true;
    for (const auto &item : roster_) {
        const auto p=item.toMap();
        if (p.value("id").toInt()==id && p.value("on_shift").toBool()) return true;
    }
    return false;
}
bool ApiBridge::canWrite() const { return role_ == "admin" || role_ == "reception"; }
bool ApiBridge::requireStaffRole() const {
    if (canWrite()) return true;
    const_cast<ApiBridge*>(this)->issue("Недостатньо прав для цієї операції.");
    return false;
}
void ApiBridge::markArrived(int appointmentId,int patientId) {
    if (!requireStaffRole()) return;
    if (appointmentId <= 0 || patientId <= 0) return issue("Некоректний номер прийому.");
    request("POST", QString("/api/appointments/%1/arrival").arg(appointmentId),
            {{"patient_id",patientId}}, [this](const QJsonValue&){
        notify("Прибуття зафіксовано.");
        emit operationCompleted("arrival");
        refresh();
    });
}
void ApiBridge::setShift(bool open) {
    if (role_ != "admin") return issue("Зміною керує лише адміністратор.");
    if (working_) return;
    working_ = true;
    error_.clear();
    emit stateChanged();
    request("POST","/api/shift-day",{{"action",open?"open":"close"}},
            [this](const QJsonValue &){
        working_ = false;
        notify("Стан зміни оновлено.");
        emit operationCompleted("shift");
        refresh();
    });
}
QString ApiBridge::localizedDay(const QString &date) const {
    const auto day=QDate::fromString(date,Qt::ISODate);
    return day.isValid()?QLocale(QLocale::Ukrainian,QLocale::Ukraine).toString(day,"d MMMM"):date;
}

void ApiBridge::loadShiftCompletion() {
    if (!authenticated() || working_) return;
    working_=true; error_.clear(); emit stateChanged();
    request("GET","/api/shift-completion",{},[this](const QJsonValue &value){
        working_=false;
        shiftCompletion_=value.toObject().toVariantMap();
        emit shiftCompletionChanged();
        emit stateChanged();
    },false,[this](const QString &){working_=false;});
}

void ApiBridge::submitShiftCompletion(const QVariantMap &fields) {
    if (!authenticated() || working_ || !shiftCompletion_.value("open").toBool()) return;
    const auto summary=fields.value("summary").toString().trimmed();
    if (summary.isEmpty()) return issue("Заповніть підсумок роботи.");
    if (role_=="psychologist" && !draftIndex_.isEmpty())
        return issue("Завершіть або синхронізуйте чернетки консультацій перед поданням звіту.");
    QJsonObject body=QJsonObject::fromVariantMap(fields);
    body.insert("summary",summary);
    body.insert("shift_date",shiftCompletion_.value("shift_date").toString());
    body.insert("report_round",shiftCompletion_.value("report_round").toInt());
    working_=true; error_.clear(); emit stateChanged();
    request("POST","/api/shift-completion",body,[this](const QJsonValue &value){
        working_=false;
        shiftCompletion_=value.toObject().toVariantMap();
        emit shiftCompletionChanged();
        notify("Звіт за зміну збережено.");
        emit operationCompleted("shift-report");
    });
}

void ApiBridge::assignPsychologist(int id,bool onShift) {
    if (role_ != "admin") return issue("Склад зміни затверджує лише адміністратор.");
    if (!rosterSupported_) return issue("Сервер ще не підтримує склад зміни. Потрібне оновлення сервера.");
    request("POST","/api/shift-psychologists",
            {{"psychologist_id",id},{"on_shift",onShift}},
            [this](const QJsonValue &){
        notify("Склад зміни оновлено.");
        emit operationCompleted("roster");
        refresh();
    });
}
void ApiBridge::setCalendarDate(const QString &date) {
    if (!canWrite() || !QDate::fromString(date, Qt::ISODate).isValid() || calendarDate_ == date) return;
    calendarDate_ = date;
    appointments_.clear();
    emit dataChanged();
    getAppointments(++calendarGeneration_);
}

void ApiBridge::loadSlots(const QString &date, int psychologistId, int roomId, int duration, int excludedId) {
    const int generation = ++slotsGeneration_;
    slots_.clear();
    slotError_.clear();
    loadingSlots_ = canWrite() && QDate::fromString(date, Qt::ISODate).isValid()
        && psychologistId > 0 && roomId > 0 && duration >= 15 && duration <= 240;
    emit slotsChanged();
    if (!loadingSlots_) return;
    QString path = QString("/api/slots?date=%1&psychologist_id=%2&room_id=%3&duration_minutes=%4")
        .arg(date).arg(psychologistId).arg(roomId).arg(duration);
    if (excludedId > 0) path += "&exclude_appointment_id=" + QString::number(excludedId);
    request("GET", path, {}, [this, generation](const QJsonValue &result) {
        if (generation != slotsGeneration_) return;
        for (const auto &slot : result.toArray()) slots_.append(slot.toString());
        loadingSlots_ = false;
        emit slotsChanged();
    }, true, [this, generation](const QString &reason) {
        if (generation != slotsGeneration_) return;
        loadingSlots_ = false;
        slotError_ = reason;
        emit slotsChanged();
    });
}

QString ApiBridge::endTime(const QString &start, int duration) const {
    const auto time = QTime::fromString(start, "HH:mm");
    return time.isValid() ? time.addSecs(duration * 60).toString("HH:mm") : QString();
}

int ApiBridge::durationMinutes(const QString &start, const QString &end) const {
    return QDateTime::fromString(start, Qt::ISODate).secsTo(QDateTime::fromString(end, Qt::ISODate)) / 60;
}

void ApiBridge::book(int patientId, int psychologistId, int roomId, const QString &date,
                     const QString &start, const QString &end, const QString &kind) {
    if (!requireStaffRole() || working_) return;
    if (!psychologistBookable(psychologistId, date))
        return issue("Психолог не включений до поточної зміни.");
    if (patientId <= 0 || psychologistId <= 0 || roomId <= 0 ||
        !QDate::fromString(date, Qt::ISODate).isValid() || start >= end)
        return issue("Оберіть пацієнта, психолога, кабінет і коректний час.");
    saveBooking({{"patient_ids", QJsonArray{patientId}},
        {"psychologist_id", psychologistId}, {"room_id", roomId}, {"kind", kind},
        {"status", "scheduled"}, {"start", date + "T" + start}, {"end", date + "T" + end}});
}

void ApiBridge::bookParticipants(const QVariantList &patientIds, int psychologistId, int roomId,
                                 const QString &date, const QString &start, const QString &end, const QString &kind) {
    if (!requireStaffRole() || working_) return;
    if (!psychologistBookable(psychologistId, date) || patientIds.isEmpty() || patientIds.size() > 30 ||
        roomId <= 0 || start >= end || !QDate::fromString(date, Qt::ISODate).isValid())
        return issue("Оберіть учасників, психолога, кабінет і час.");
    if (!QStringList{"individual","child","crisis","group","family"}.contains(kind) ||
        (patientIds.size() > 1 && kind != "group" && kind != "family"))
        return issue("Для кількох учасників оберіть сімейний або груповий прийом.");
    QJsonArray ids;
    for (const auto &value : patientIds) {
        const int id = value.toInt();
        if (id <= 0 || ids.contains(id)) return issue("Перевірте список учасників.");
        ids.append(id);
    }
    saveBooking({{"patient_ids", ids}, {"psychologist_id", psychologistId}, {"room_id", roomId},
        {"kind",kind}, {"status","scheduled"}, {"start",date+"T"+start}, {"end",date+"T"+end}});
}

void ApiBridge::moveBooking(const QVariantMap &appointment, int roomId,
                            const QString &date, const QString &start, const QString &end) {
    if (!requireStaffRole() || working_) return;
    const int id = appointment.value("id").toInt();
    const int psychologistId = appointment.value("psychologist_id").toInt();
    const QString status = appointment.value("status").toString();
    if (id <= 0 || roomId <= 0 || start >= end || !QDate::fromString(date, Qt::ISODate).isValid() ||
        !QStringList{"scheduled", "confirmed", "draft"}.contains(status) || !psychologistBookable(psychologistId, date))
        return issue("Цей прийом не можна перенести на вибрану дату.");
    QJsonArray patientIds;
    for (const auto &patient : appointment.value("patients").toList()) {
        const auto attendee = patient.toMap();
        if (!attendee.value("arrived_at").toString().isEmpty() ||
            !attendee.value("started_at").toString().isEmpty() ||
            !attendee.value("completed_at").toString().isEmpty() ||
            !attendee.value("visit_status").toString().isEmpty())
            return issue("Прийом уже має зафіксований статус учасника.");
        patientIds.append(attendee.value("id").toInt());
    }
    if (patientIds.isEmpty()) return issue("У прийомі немає учасників.");
    saveBooking({{"patient_ids", patientIds}, {"psychologist_id", psychologistId},
        {"room_id", roomId}, {"kind", appointment.value("kind").toString()}, {"status", status},
        {"note", appointment.value("note").toString()}, {"start", date + "T" + start}, {"end", date + "T" + end}}, id);
}

void ApiBridge::saveBooking(QJsonObject booking, int id) {
    if (id == 0) {
        if (booking != pendingBooking_) {
            pendingBooking_ = booking;
            bookingKey_ = QUuid::createUuid().toString(QUuid::WithoutBraces);
        }
        booking.insert("client_key", bookingKey_);
    }
    working_ = true;
    error_.clear();
    emit stateChanged();
    const QString path = id > 0 ? "/api/appointments/" + QString::number(id) : "/api/appointments";
    request(id > 0 ? "PATCH" : "POST", path, booking, [this, id](const QJsonValue &) {
        if (id == 0) { pendingBooking_ = {}; bookingKey_.clear(); }
        working_ = false;
        notify(id > 0 ? "Прийом перенесено." : "Пацієнта записано на прийом.");
        emit operationCompleted("booking");
        refresh();
    });
}
void ApiBridge::registerPatient(const QString &name,const QString &phone,
                                const QString &dob,const QString &category,int psychologistId, bool bookAfter) {
    if (!requireStaffRole() || working_) return;
    if (name.trimmed().isEmpty()||phone.trimmed().isEmpty()||psychologistId<=0)
        return issue("Заповніть обов'язкові поля.");
    working_ = true;
    error_.clear();
    emit stateChanged();
    request("POST","/api/patients",{{"name",name.trimmed()},{"phone",phone.trimmed()},
        {"dob",dob},{"category",category},{"psychologist_id",psychologistId}},
        [this, name, psychologistId, bookAfter](const QJsonValue &result){
        working_ = false;
        notify("Картку пацієнта створено.");
        searchPatients(QString());
        emit operationCompleted("patient");
        emit patientRegistered({{"id", result.toObject().value("id").toInt()},
            {"name", name.trimmed()}, {"psychologist_id", psychologistId}}, bookAfter);
        refresh();
    });
}

namespace {
const QHash<QString, QString> adminEndpoints{
    {"staff-availability", "/api/admin/staff-availability"}, {"kiosks", "/api/admin/kiosks"},
    {"service-state", "/api/admin/service-state"},
    {"templates", "/api/document-templates"}, {"tv-displays", "/api/admin/tv-displays"}, {"team", "/api/users"}, {"rooms", "/api/rooms"}, {"services", "/api/services"},
    {"access", "/api/reception-access"}, {"workflow", "/api/settings/workflow"},
    {"center", "/api/settings/center"}, {"sessions", "/api/admin/sessions"}, {"audit", "/api/audit"},
    {"permissions", "/api/admin/module-permissions"}
};
}

void ApiBridge::loadAdminSection(const QString &section) {
    if (!adminEdition_ || role_ != "admin" || !adminEndpoints.contains(section)) return;
    const int generation = ++adminGeneration_;
    if (adminSection_ != section) {
        adminSection_ = section;
        adminRows_.clear(); adminDetails_.clear(); serviceChoices_.clear(); staffChoices_.clear();
        emit dataChanged();
    }
    if (section == "team" || section == "center") {
        request("GET", "/api/services", {}, [this, generation](const QJsonValue &result) {
            if (generation != adminGeneration_) return;
            serviceChoices_ = result.toArray().toVariantList();
            emit dataChanged();
        }, true);
    }
    if (section == "staff-availability" && staffChoices_.isEmpty()) {
        request("GET", "/api/users", {}, [this, generation](const QJsonValue &result) {
            if (generation != adminGeneration_) return;
            staffChoices_ = result.toArray().toVariantList();
            emit dataChanged();
        });
    }
    request("GET", adminEndpoints.value(section), {}, [this, generation](const QJsonValue &result) {
        if (generation != adminGeneration_) return;
        adminRows_ = result.toArray().toVariantList();
        adminDetails_ = result.toObject().toVariantMap();
        emit dataChanged();
    });
}

void ApiBridge::saveAdminEntry(const QString &section, int id, const QVariantMap &fields) {
    if (!adminEdition_ || role_ != "admin" || working_ || section != adminSection_) return;
    const bool item = section == "team" || section == "rooms" || section == "services" ||
        section == "tv-displays" || section == "templates" || section == "kiosks" || section == "staff-availability";
    if (!item && section != "access" && section != "workflow" && section != "center" && section != "service-state") return;
    QString path = adminEndpoints.value(section);
    const bool creates = section == "access" || section == "service-state" || (item && id == 0);
    if (item && id > 0) path += "/" + QString::number(id);
    working_ = true;
    error_.clear();
    emit stateChanged();
    request(creates ? "POST" : "PATCH", path, QJsonObject::fromVariantMap(fields),
            [this, section](const QJsonValue &result) {
        if (section == "kiosks") {
            kioskCredential_ = result.toObject().value("token").toString();
            emit dataChanged();
        }
        working_ = false;
        notify("Зміни збережено.");
        emit operationCompleted("admin");
        loadAdminSection(section);
        if (section == "center") loadCenterConfiguration();
        refresh();
    });
}

void ApiBridge::clearKioskCredential() {
    kioskCredential_.clear();
    emit dataChanged();
}

void ApiBridge::removeAdminEntry(const QString &section, int id) {
    if (!adminEdition_ || role_ != "admin" || working_ || adminSection_ != section || id <= 0 ||
        (section != "kiosks" && section != "staff-availability")) return;
    working_ = true;
    error_.clear();
    emit stateChanged();
    request("DELETE", adminEndpoints.value(section), {{"id", id}}, [this, section](const QJsonValue &) {
        working_ = false;
        notify(section == "kiosks" ? "Доступ кіоску відкликано." : "Запис графіка скасовано.");
        if (adminSection_ == section) loadAdminSection(section);
        refresh();
    });
}

void ApiBridge::saveModulePermissions(int userId, const QVariantList &blockedModules) {
    if (!adminEdition_ || role_ != "admin" || working_ || userId <= 0) return;
    working_ = true;
    error_.clear();
    emit stateChanged();
    request("POST", "/api/admin/module-permissions",
            {{"user_id",userId}, {"blocked_modules",QJsonArray::fromVariantList(blockedModules)}},
            [this](const QJsonValue &) {
        working_ = false;
        notify("Права працівника оновлено. Обмеження перевіряються сервером.");
        emit operationCompleted("permissions");
        loadAdminSection("permissions");
    });
}

void ApiBridge::endSession(const QString &id) {
    if (!adminEdition_ || role_ != "admin" || working_ ||
        !QRegularExpression("^[0-9a-f]{64}$").match(id).hasMatch()) return;
    working_ = true;
    emit stateChanged();
    request("DELETE", "/api/admin/sessions/" + id, {}, [this](const QJsonValue &) {
        working_ = false;
        notify("Сеанс завершено.");
        loadAdminSection("sessions");
    });
}

void ApiBridge::endUserSessions(int userId) {
    if (!adminEdition_ || role_ != "admin" || working_ || userId <= 0) return;
    working_ = true;
    error_.clear();
    emit stateChanged();
    request("DELETE", QString("/api/users/%1/sessions").arg(userId), {}, [this](const QJsonValue &) {
        working_ = false;
        notify("Сеанси працівника завершено.");
        loadAdminSection("team");
    });
}

bool ApiBridge::localDatabaseTools() const {
    const QString host = QUrl(origin_).host();
    return adminEdition_ && (host == "localhost" || host == "127.0.0.1" || host == "::1")
        && QFileInfo("/usr/local/sbin/lemvori-carectl").isExecutable();
}

void ApiBridge::runDatabaseTool(const QStringList &arguments) {
    if (role_ != "admin" || !localDatabaseTools() || databaseWorking_) return;
    databaseWorking_ = true;
    working_ = true;
    notify("Виконуємо операцію PostgreSQL…");
    auto *process = new QProcess(this);
    const int generation = sessionGeneration_;
    connect(process, &QProcess::errorOccurred, this, [this, process, generation](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart) return;
        databaseWorking_ = false;
        if (generation == sessionGeneration_) issue("Не вдалося запустити локальне керування базою.");
        process->deleteLater();
    });
    connect(process, &QProcess::finished, this, [this, process, arguments, generation](int code, QProcess::ExitStatus status) {
        databaseWorking_ = false;
        process->deleteLater();
        if (generation != sessionGeneration_) return;
        working_ = false;
        if (status != QProcess::NormalExit || code != 0) {
            issue(QString("Операцію PostgreSQL не завершено (код %1). Перевірте lemvori-carectl.").arg(code));
        } else if (arguments.first() == "restore" || arguments.first() == "restore-latest") {
            clearSession();
            notify("Резервну копію перевірено і базу відновлено. Повторно ввійдіть до центру.");
        } else {
            notify("Резервну копію збережено в каталозі /var/backups/lemvori-care/.");
            refresh();
        }
    });
    process->start("/usr/bin/pkexec", QStringList{"/usr/local/sbin/lemvori-carectl"} + arguments);
}

void ApiBridge::databaseBackup() {
    runDatabaseTool({"backup"});
}

void ApiBridge::databaseRestore(const QUrl &file, const QString &confirmation) {
    const QString path = file.toLocalFile();
    if (confirmation.trimmed() != "ВІДНОВИТИ" || !path.startsWith("/var/backups/lemvori-care/lemvori-core-") || (!path.endsWith(".dump") && !path.endsWith(".dump.age")))
        return issue("Оберіть резервну копію .dump.age і введіть ВІДНОВИТИ.");
    if (!adminEdition_ || role_ != "admin" || !localDatabaseTools() || working_)
        return issue("Відновлення дозволене тільки адміністратору на серверному ПК.");
    runDatabaseTool({"restore", path, confirmation});

}

void ApiBridge::restoreLatestBackup(const QString &confirmation) {
    if (confirmation.trimmed() != "ВІДНОВИТИ")
        return issue("Для відновлення введіть ВІДНОВИТИ.");
    if (!adminEdition_ || role_!="admin" || !localDatabaseTools() || working_)
        return issue("Відновлення доступне адміністратору на серверному ПК.");
    runDatabaseTool({"restore-latest", confirmation});
}

void ApiBridge::loadDischarges() {
    if (role_ != "director" && role_ != "admin") return;
    request("GET", "/api/discharges", {}, [this](const QJsonValue &result) {
        dischargeRows_ = result.toArray().toVariantList();
        emit dataChanged();
    });
}

void ApiBridge::reviewDischarge(int id, int revision, bool approve, const QString &reason) {
    if ((role_ != "director" && role_ != "admin") || working_ || id <= 0 || revision <= 0) return;
    if (!approve && reason.trimmed().isEmpty()) return issue("Вкажіть причину повернення.");
    working_ = true;
    error_.clear();
    emit stateChanged();
    request("POST", QString("/api/discharges/%1/workflow").arg(id),
            {{"action", approve ? "approve" : "return"}, {"revision", revision}, {"reason", reason.trimmed()}},
            [this](const QJsonValue &) {
        working_ = false;
        notify("Статус виписки оновлено.");
        emit operationCompleted("discharge");
        loadDischarges();
    });
}

void ApiBridge::cancelBooking(int id, const QString &reason) {
    if (!requireStaffRole() || id <= 0 || working_) return;
    if (reason.trimmed().isEmpty()) return issue("Вкажіть причину скасування.");
    working_ = true;
    error_.clear();
    emit stateChanged();
    request("PATCH", "/api/appointments/" + QString::number(id),
            {{"status", "cancelled"}, {"cancellation_reason", reason.trimmed()}}, [this](const QJsonValue &) {
        working_ = false;
        notify("Прийом скасовано.");
        emit operationCompleted("cancel");
        refresh();
    });
}

void ApiBridge::exportProfile(const QUrl &file, bool localOnly) {
    if (!adminEdition_ || role_ != "admin" || !file.isLocalFile()) return;
    const QString path = file.toLocalFile();
    request("GET", localOnly ? "/api/mobile-config?lan=1" : "/api/mobile-config?stable=1",
            {}, [this, path](const QJsonValue &result) {
        const auto profile = result.toObject();
        if (profile.value("format").toString() != "quremed.solvia.mobile" ||
            profile.value("api_url").toString().isEmpty())
            return issue("Сервер не надав файл підключення.");
        const QByteArray bytes = QJsonDocument(profile).toJson();
        QSaveFile output(path);
        if (!output.open(QIODevice::WriteOnly) || output.write(bytes) != bytes.size() || !output.commit())
            return issue("Не вдалося зберегти файл підключення.");
        notify("Файл підключення збережено.");
    });
}

namespace {
const QHash<QString, QString> workspaceEndpoints{
    {"handover", "/api/operations/handover"}, {"waiting", "/api/waiting-list"},
    {"families", "/api/families"}, {"archive", "/api/patient-directory"},
    {"shiftArchive", "/api/clinical/shift-archive"},
    {"supervisions", "/api/supervisions"}, {"messages", "/api/staff/messages"},
    {"recipients", "/api/staff/recipients"}, {"reports", "/api/shift-reports"},
    {"shiftReports", "/api/shift-completion/history"},
    {"workload", "/api/stats"}, {"tv", "/api/tv/candidates"},
    {"kioskQueue", "/api/kiosk-queue"}, {"devices", "/api/admin/devices"}, {"recovery", "/api/admin/recovery"}
};
}

bool ApiBridge::workspaceAllowed(const QString &section) const {
    if (!authenticated()) return false;
    if (section == "shiftReports") return true;
    if (role_ == "admin" && adminEdition_) return workspaceEndpoints.contains(section) || section == "patient";
    const QHash<QString,QString> modules{{"handover","appointments"},{"waiting","appointments"},{"tv","appointments"},{"kioskQueue","appointments"},
        {"families","patients"},{"archive","patients"},{"shiftArchive","clinical"},{"patient","patients"},{"supervisions","reports"},
        {"workload","reports"},{"reports","reports"},{"messages","messages"},{"recipients","messages"}};
    if (!moduleEnabled(modules.value(section))) return false;
    // Patient registration remains accessible when optional clinical, document or rehab modules are disabled.
    // The server enforces role-based access and redacts private clinical content for reception staff.
    if (role_ == "reception" && !adminEdition_)
        return QStringList{"handover", "waiting", "families", "tv", "kioskQueue", "patient"}.contains(section);
    if (role_ == "director" && !adminEdition_)
        return (section == "shiftArchive" && shiftArchiveAccess_) ||
            QStringList{"supervisions", "messages", "recipients", "workload"}.contains(section);
    if (role_ == "psychologist" && !adminEdition_)
        return section == "shiftArchive" || section == "patient";
    return false;
}

void ApiBridge::loadWorkspace(const QString &section, const QString &query, const QString &from, const QString &to) {
    if (!workspaceAllowed(section) || !workspaceEndpoints.contains(section)) return;
    const int generation = ++workspaceGeneration_;
    if (workspaceSection_ != section || workspaceQuery_ != query || workspaceFrom_ != from || workspaceTo_ != to) {
        workspaceRows_.clear(); workspaceDetails_.clear();
    }
    workspaceSection_ = section; workspaceQuery_ = query; workspaceFrom_ = from; workspaceTo_ = to;
    workspaceLoading_ = true; workspaceError_.clear(); emit workspaceChanged();
    QUrlQuery params;
    if (section == "archive") {
        // The date-from argument is unused for archive; Qt passes the archive page here.
        bool validPage = false;
        const int archivePage = from.toInt(&validPage);
        params.addQueryItem("status", "archived");
        params.addQueryItem("q", query);
        params.addQueryItem("page_size", "100");
        params.addQueryItem("page", QString::number(validPage && archivePage > 0 ? archivePage : 1));
    }
    if (section == "shiftArchive" && !from.isEmpty()) {
        if (!QDate::fromString(from, Qt::ISODate).isValid()) {
            workspaceLoading_=false; workspaceError_="Перевірте дату зміни."; emit workspaceChanged(); return;
        }
        params.addQueryItem("date", from);
    }
    if (section == "workload" || section == "reports" || section == "shiftReports") {
        const QString start = from.isEmpty() ? QDate::currentDate().toString("yyyy-MM-01") : from;
        const QString end = to.isEmpty() ? QDate::currentDate().toString(Qt::ISODate) : to;
        if (!QDate::fromString(start, Qt::ISODate).isValid() || !QDate::fromString(end, Qt::ISODate).isValid() || start > end) {
            workspaceLoading_ = false; workspaceError_ = "Перевірте період звіту."; emit workspaceChanged(); return;
        }
        params.addQueryItem("from", start); params.addQueryItem("to", end);
    }
    const QString path = workspaceEndpoints.value(section) + (params.isEmpty() ? "" : "?" + params.toString(QUrl::FullyEncoded));
    request("GET", path, {}, [this, generation, section](const QJsonValue &result) {
        if (generation != workspaceGeneration_) return;
        workspaceDetails_ = result.toObject().toVariantMap();
        workspaceRows_ = (section == "archive" || section == "shiftArchive") ? result.toObject().value("items").toArray().toVariantList()
            : section == "workload" ? result.toObject().value("load").toArray().toVariantList() : result.toArray().toVariantList();
        workspaceLoading_ = false; emit workspaceChanged();
    }, true, [this, generation](const QString &reason) {
        if (generation != workspaceGeneration_) return;
        workspaceLoading_ = false; workspaceError_ = reason;
        workspaceRows_.clear(); workspaceDetails_.clear(); emit workspaceChanged();
    });
}

void ApiBridge::openPatient(int id) {
    if (!workspaceAllowed("patient") || id <= 0) return;
    intakeRequests_.clear(); intakeServices_.clear(); intakeKey_.clear(); intakeService_.clear();
    const int generation = ++recordGeneration_;
    patientRecord_.clear(); familyOptions_.clear(); rehabilitationGoals_.clear(); clearPatientOrders();
    patientTimeline_.clear(); patientNextVisit_.clear(); patientNextVisitKnown_ = false;
    ++patientVisitGeneration_; patientVisits_.clear(); patientVisitsTotal_ = 0;
    patientVisitsPage_ = 1; patientVisitsPeriod_ = "upcoming"; patientVisitsError_.clear(); patientVisitsLoading_ = false;
    emit patientRecordChanged();
    if (moduleEnabled("documents")) request("GET", "/api/document-templates", {}, [this, generation](const QJsonValue &value) {
        if (generation != recordGeneration_) return;
        documentTemplates_ = value.toArray().toVariantList(); emit patientRecordChanged();
    });
    if (canWrite()) request("GET", "/api/families", {}, [this, generation](const QJsonValue &value) {
        if (generation != recordGeneration_) return;
        familyOptions_ = value.toArray().toVariantList(); emit patientRecordChanged();
    });
    request("GET", "/api/patients/" + QString::number(id), {}, [this, generation](const QJsonValue &value) {
        if (generation != recordGeneration_) return;
        patientRecord_ = value.toObject().toVariantMap(); emit patientRecordChanged();
        if (moduleEnabled("appointments")) loadPatientVisits("upcoming", 1);
        loadPatientRehabilitation();
    });
}
void ApiBridge::loadPatientVisits(const QString &period, int page) {
    if (!workspaceAllowed("patient") || patientRecord_.value("id").toInt()<=0) return;
    if (period!="upcoming" && period!="history") return;
    if (page<1 || page>100000) return;
    const int id=patientRecord_.value("id").toInt();
    const int generation=recordGeneration_;
    const int visitGeneration=++patientVisitGeneration_;
    if (period == "upcoming" && page == 1) nextVisitGeneration_ = visitGeneration;
    patientVisitsPeriod_=period; patientVisitsPage_=page; patientVisits_.clear();
    patientVisitsTotal_=0; patientVisitsError_.clear(); patientVisitsLoading_=true;
    emit patientRecordChanged();
    QUrlQuery query;
    query.addQueryItem("period", period);
    query.addQueryItem("page", QString::number(page));
    const QString path="/api/patients/"+QString::number(id)+"/appointments?"+query.toString(QUrl::FullyEncoded);
    request("GET", path, {}, [this,generation,visitGeneration,id,page](const QJsonValue&value){
        if (generation!=recordGeneration_ || patientRecord_.value("id").toInt()!=id) return;
        const auto response=value.toObject();
        if (visitGeneration == nextVisitGeneration_) {
            // The overview keeps the nearest appointment while staff browse other pages.
            const auto items = response.value("items").toArray();
            patientNextVisit_ = items.isEmpty() ? QVariantMap{} : items.first().toObject().toVariantMap();
            patientNextVisitKnown_ = true;
        }
        if (visitGeneration!=patientVisitGeneration_) { emit patientRecordChanged(); return; }
        patientVisits_=response.value("items").toArray().toVariantList();
        patientVisitsTotal_=response.value("total").toInt();
        patientVisitsPage_=response.value("page").toInt(page);
        patientVisitsLoading_=false; emit patientRecordChanged();
    }, true, [this,generation,visitGeneration](const QString&error){
        if (generation!=recordGeneration_ || visitGeneration!=patientVisitGeneration_)return;
        patientVisitsLoading_=false; patientVisitsError_=error; patientVisits_.clear();
        emit patientRecordChanged();
    });
}

void ApiBridge::loadPatientTimeline(const QString &filter, int page) {
    const int id = patientRecord_.value("id").toInt();
    const QStringList filters{"all", "visits", "documents", "care"};
    if (!workspaceAllowed("patient") || id <= 0 || !filters.contains(filter) || page < 1 || page > 99999) return;
    const int record = recordGeneration_;
    const int generation = ++timelineGeneration_;
    patientTimeline_.insert("loading", true);
    patientTimeline_.insert("error", QString());
    patientTimeline_.insert("items", QVariantList());
    patientTimeline_.insert("filter", filter);
    patientTimeline_.insert("page", page);
    patientTimeline_.insert("has_more", false);
    emit patientRecordChanged();
    const QString path = QString("/api/patients/%1/timeline?filter=%2&page=%3").arg(id).arg(filter).arg(page);
    request("GET", path, {}, [this, record, generation, filter](const QJsonValue &result) {
        if (record != recordGeneration_ || generation != timelineGeneration_) return;
        patientTimeline_ = result.toObject().toVariantMap();
        patientTimeline_.insert("filter", filter);
        patientTimeline_.insert("loading", false);
        emit patientRecordChanged();
    }, true, [this, record, generation](const QString &reason) {
        if (record != recordGeneration_ || generation != timelineGeneration_) return;
        patientTimeline_.insert("loading", false);
        patientTimeline_.insert("error", reason);
        emit patientRecordChanged();
    });
}

void ApiBridge::loadPatientRehabilitation() {
    const int patient = patientRecord_.value("id").toInt();
    if (patient <= 0 || !workspaceAllowed("patient") || !moduleEnabled("rehabilitation") ||
        (role_ != "admin" && role_ != "psychologist")) return;
    const int record = recordGeneration_;
    const int generation = ++rehabGeneration_;
    request("GET", "/api/patients/" + QString::number(patient) + "/rehab-goals", {},
            [this, record, generation](const QJsonValue &value) {
        if (record != recordGeneration_ || generation != rehabGeneration_) return;
        rehabilitationGoals_ = value.toArray().toVariantList();
        emit patientRecordChanged();
    });
}

void ApiBridge::savePatientRehabilitation(int goalId, const QVariantMap &fields) {
    const int patient = patientRecord_.value("id").toInt();
    if (working_ || role_ != "psychologist" || !workspaceAllowed("patient") ||
        !moduleEnabled("rehabilitation") || patient <= 0 || goalId < 0) return;
    auto body = QJsonObject::fromVariantMap(fields);
    QString path = "/api/patients/" + QString::number(patient) + "/rehab-goals";
    if (goalId > 0) {
        const auto goal = std::find_if(rehabilitationGoals_.cbegin(), rehabilitationGoals_.cend(),
                                      [goalId](const QVariant &row) { return row.toMap().value("id").toInt() == goalId; });
        if (goal == rehabilitationGoals_.cend() || goal->toMap().value("course_status").toString() != "active")
            return issue("Ця ціль уже недоступна для змін. Оновіть план.");
        path = "/api/rehab-goals/" + QString::number(goalId);
    }

    QJsonObject fingerprint = body;
    fingerprint.insert("_path", path);
    if (fingerprint != mutationBody_) {
        mutationBody_ = fingerprint;
        mutationKey_ = QUuid::createUuid().toString(QUuid::WithoutBraces);
    }
    body.insert("client_key", mutationKey_);
    const int record = recordGeneration_;
    working_ = true; error_.clear(); emit stateChanged();
    request(goalId > 0 ? "PATCH" : "POST", path, body, [this, record](const QJsonValue &) {
        working_ = false; mutationBody_ = {}; mutationKey_.clear();
        notify("План реабілітації оновлено.");
        if (record != recordGeneration_) return;
        emit operationCompleted("patientRehabilitation");
        loadPatientRehabilitation();
    });
}

void ApiBridge::updatePatientReferral(int referralId, const QString &status) {
    if (!workspaceAllowed("patient") || working_ || referralId<=0 ||
        (role_!="admin" && role_!="reception")) return;
    const QStringList allowed{"recommended","sent","completed","cancelled"};
    if(!allowed.contains(status))return issue("Оберіть коректний статус направлення.");
    bool belongs=false;
    for(const auto &entry:patientRecord_.value("referrals").toList()) {
        const auto referral=entry.toMap();
        if(referral.value("id").toInt()==referralId) {
            belongs=referral.value("status").toString()!=status;
            break;
        }
    }
    if (!belongs) return issue("Направлення не належить відкритій картці або статус не змінено.");
    const int patientId=patientRecord_.value("id").toInt();
    const int generation=recordGeneration_;
    working_=true;error_.clear();emit stateChanged();
    request("PATCH","/api/referrals/"+QString::number(referralId),
        {{"status",status}},[this,patientId,generation](const QJsonValue&){
        working_=false;notify("Статус направлення оновлено.");
        emit operationCompleted("referral");
        if(generation==recordGeneration_ && patientRecord_.value("id").toInt()==patientId)
            openPatient(patientId);
    });
}

void ApiBridge::exportAppointmentTicket(const QUrl &file) {
    if (!workspaceAllowed("patient") || patientRecord_.value("id").toInt()<=0 || !file.isLocalFile())
        return issue("Відкрийте картку пацієнта для друку талона.");
    if (patientVisitsPeriod_!="upcoming" || patientVisitsLoading_ || patientVisits_.isEmpty())
        return issue("Спочатку завантажте майбутні прийоми пацієнта.");
    const auto next=patientVisits_.first().toMap();
    if (next.value("start").toString().isEmpty())
        return issue("У найближчого прийому немає дати.");
    const auto patient = patientRecord_;
    writeAppointmentTicket(file, patient, next);
}

void ApiBridge::exportKioskTicket(const QUrl &file, int appointmentId) {
    if (!workspaceAllowed("patient") || !canWrite() || !file.isLocalFile() || working_) return;
    const auto patient = patientRecord_;
    const int patientId = patient.value("id").toInt();
    if (patientId <= 0 || appointmentId <= 0 || patientVisitsPeriod_ != "upcoming") return;
    QVariantMap visit;
    for (const auto &item : std::as_const(patientVisits_)) {
        const auto row = item.toMap();
        if (row.value("id").toInt() == appointmentId) { visit = row; break; }
    }
    if (visit.isEmpty() || !visit.value("arrived_at").toString().isEmpty()) return;
    const int generation = recordGeneration_;
    working_ = true; error_.clear(); emit stateChanged();
    request("POST", "/api/appointments/" + QString::number(appointmentId) + "/kiosk-code",
            {{"patient_id", patientId}}, [this, file, generation, patient, visit](const QJsonValue &result) {
        working_ = false; emit stateChanged();
        if (generation != recordGeneration_) return;
        const auto code = result.toObject().value("code").toString();
        if (code.isEmpty()) return issue("Сервер не повернув код прибуття.");
        writeAppointmentTicket(file, patient, visit, code);
    });
}

void ApiBridge::writeAppointmentTicket(const QUrl &file, const QVariantMap &patient, const QVariantMap &next,
                                       const QString &kioskCode) {
    QString html=CarePdf::centerHeader(centerConfiguration_);
    html+="<h1>Талон на прийом</h1>";
    html+="<p><b>Пацієнт:</b> "+CarePdf::text(patient.value("name"))+"</p>";
    html+="<p><b>Номер картки:</b> "+CarePdf::text(patient.value("patient_no"))+"</p>";
    html+="<p><b>Дата й час:</b> "+CarePdf::text(next.value("start"))+"</p>";
    html+="<p><b>Спеціаліст:</b> "+CarePdf::text(next.value("psychologist"))+"</p>";
    html+="<p><b>Кабінет:</b> "+CarePdf::text(next.value("room"))+"</p>";
    html += QStringLiteral("<p style='font-size:10pt;color:#4A5C6A'>"
        "Цей талон підтверджує інформацію про запис на момент друку. "
        "При перенесенні або скасуванні прийому уточніть актуальний час у реєстратурі.</p>");
    if (!kioskCode.isEmpty()) {
        const auto formatted = kioskCode.left(4) + "-" + kioskCode.mid(4, 4) + "-" + kioskCode.right(4);
        html += "<h2>Код прибуття в Lemvori Kiosk</h2><p><b>" + formatted.toUpper() +
                "</b></p><p>Введіть код у кіоску в день прийому. Новий код замінює попередній.</p>";
    }
    html+=CarePdf::centerFooter(centerConfiguration_);
    if(!CarePdf::save(file,"Талон на прийом · "+patient.value("name").toString(),html))
        return issue("Не вдалося зберегти талон PDF.");
    notify("Талон майбутнього прийому збережено у PDF.");
}

void ApiBridge::clearPatientOrders() {
    patientOrders_.clear();
    patientCoursePlan_.clear();
    orderCourseId_ = 0;
    ++ordersRequestGeneration_;
    ++coursePlanGeneration_;
    patientOrdersLoading_ = patientOrdersMore_ = orderAttachmentsAllowed_ = false;
    orderRequestKey_.clear();
    orderRequestFields_ = {};
}

QString ApiBridge::patientOrdersPath() const {
    const int id = patientRecord_.value("id").toInt();
    if (id <= 0 || !workspaceAllowed("patient") || !moduleEnabled("clinical") ||
        (role_ != "admin" && role_ != "psychologist")) return {};
    return "/api/patients/" + QString::number(id) + "/orders";
}

void ApiBridge::loadPatientOrders(bool more) {
    auto path = patientOrdersPath();
    if (path.isEmpty() || patientOrdersLoading_ || (more && !patientOrdersMore_)) return;
    if (orderCourseId_ > 0) path += "?course_id=" + QString::number(orderCourseId_);
    if (more) path += QString(orderCourseId_ > 0 ? "&before=" : "?before=") + patientOrders_.last().toMap().value("id").toString();
    const int generation = ordersRequestGeneration_;
    patientOrdersLoading_ = true;
    request("GET", path, {}, [this, generation, more](const QJsonValue &value) {
        if (generation != ordersRequestGeneration_) return;
        const auto response = value.toObject();
        const auto rows = response.value("items").toArray().toVariantList();
        if (!more) patientOrders_.clear();
        patientOrders_.append(rows);
        patientOrdersLoading_ = false;
        patientOrdersMore_ = rows.size() == 50;
        orderAttachmentsAllowed_ = response.value("can_attach").toBool();
        emit patientRecordChanged();
    }, false, [this, generation](const QString &reason) {
        if (generation != ordersRequestGeneration_) return;
        patientOrdersLoading_ = false;
        issue(reason);
    });
}

void ApiBridge::filterPatientOrders(int courseId) {
    if (courseId != orderCourseId_) {
        orderCourseId_ = courseId;
        ++ordersRequestGeneration_;
        patientOrders_.clear();
        patientOrdersMore_ = patientOrdersLoading_ = false;
        emit patientRecordChanged();
    }
    loadPatientOrders();
}

void ApiBridge::loadPatientCoursePlan(int courseId) {
    const int patientId = patientRecord_.value("id").toInt();
    if (courseId <= 0 || patientId <= 0 || !moduleEnabled("rehabilitation") ||
        !moduleEnabled("clinical") || (role_ != "admin" && role_ != "psychologist")) return;
    const int generation = ++coursePlanGeneration_;
    patientCoursePlan_ = {{"id", courseId}, {"loading", true}};
    emit patientRecordChanged();
    const auto path = QString("/api/patients/%1/courses/%2/plan").arg(patientId).arg(courseId);
    request("GET", path, {}, [this, generation](const QJsonValue &value) {
        if (generation != coursePlanGeneration_) return;
        patientCoursePlan_ = value.toObject().toVariantMap();
        emit patientRecordChanged();
    }, true, [this, generation, courseId](const QString &reason) {
        if (generation != coursePlanGeneration_) return;
        patientCoursePlan_ = {{"id", courseId}, {"error", reason}};
        emit patientRecordChanged();
    });
}

void ApiBridge::writePatientOrder(const QByteArray &method, const QString &suffix, const QJsonObject &fields) {
    const auto path = patientOrdersPath();
    if (path.isEmpty() || working_ || patientOrdersLoading_) return;
    const int generation = recordGeneration_;
    working_ = true; error_.clear(); emit stateChanged();
    request(method, path + suffix, fields, [this, generation](const QJsonValue &) {
        working_ = false; emit stateChanged();
        if (generation != recordGeneration_) return;
        orderRequestKey_.clear();
        orderRequestFields_ = {};
        notify("Призначення оновлено.");
        emit operationCompleted("patientOrder");
        loadPatientOrders();
    });
}

void ApiBridge::savePatientOrder(const QVariantMap &fields) {
    if (patientOrdersPath().isEmpty() || working_) return;
    auto body = QJsonObject::fromVariantMap(fields);
    if (orderCourseId_ > 0) body.insert("course_id", orderCourseId_);
    if (orderRequestFields_ != body || orderRequestKey_.isEmpty()) {
        orderRequestFields_ = body;
        orderRequestKey_ = QUuid::createUuid().toString(QUuid::WithoutBraces);
    }
    body.insert("client_key", orderRequestKey_);
    writePatientOrder("POST", {}, body);
}

void ApiBridge::updatePatientOrder(int id, const QString &status, const QString &note) {
    if (id > 0 && (status == "in_progress" || status == "completed" || status == "cancelled"))
        writePatientOrder("PATCH", "/" + QString::number(id), {{"status", status}, {"note", note}});
}

void ApiBridge::addOrderAttachment(int id, const QUrl &file) {
    if (!orderAttachmentsAllowed_ || patientOrdersPath().isEmpty() || working_ || id <= 0 || !file.isLocalFile()) return;
    QFile source(file.toLocalFile());
    if (!source.open(QIODevice::ReadOnly)) return issue("Не вдалося відкрити вкладення.");
    constexpr qint64 maxSize = 1425000;
    const auto contents = source.read(maxSize + 1);
    if (contents.isEmpty() || contents.size() > maxSize)
        return issue("Оберіть непорожній файл розміром до 1,4 МБ.");
    QString media;
    if (contents.startsWith("%PDF-")) media = "application/pdf";
    else if (contents.startsWith(QByteArray::fromHex("89504e470d0a1a0a"))) media = "image/png";
    else if (contents.startsWith(QByteArray::fromHex("ffd8ff"))) media = "image/jpeg";
    else return issue("Оберіть PDF, PNG або JPEG.");
    writePatientOrder("POST", "/" + QString::number(id) + "/attachments",
        {{"name", file.fileName()}, {"media_type", media}, {"contents", QString::fromLatin1(contents.toBase64())}});
}

void ApiBridge::saveOrderAttachment(int id, int attachment, const QUrl &file) {
    const auto path = patientOrdersPath();
    if (!orderAttachmentsAllowed_ || path.isEmpty() || id <= 0 || attachment <= 0 || !file.isLocalFile()) return;
    const int generation = recordGeneration_;
    request("GET", path + "/" + QString::number(id) + "/attachments/" + QString::number(attachment), {},
            [this, generation, file](const QJsonValue &result) {
        if (generation != recordGeneration_) return;
        const auto bytes = QByteArray::fromBase64(result.toObject().value("contents").toString().toLatin1());
        QSaveFile output(file.toLocalFile());
        if (bytes.isEmpty() || !output.open(QIODevice::WriteOnly) ||
            !output.setPermissions(QFileDevice::ReadOwner | QFileDevice::WriteOwner) ||
            output.write(bytes) != bytes.size() || !output.commit())
            return issue("Не вдалося зберегти вкладення.");
        notify("Вкладення збережено.");
    });
}

void ApiBridge::closePatient() {
    intakeRequests_.clear(); intakeServices_.clear(); intakeKey_.clear(); intakeService_.clear();
    ++recordGeneration_; ++detailGeneration_; ++patientVisitGeneration_;
    patientRecord_.clear(); patientVisits_.clear(); patientVisitsTotal_=0; clearPatientOrders();
    patientTimeline_.clear(); patientNextVisit_.clear(); patientNextVisitKnown_ = false;
    patientVisitsPage_=1; patientVisitsError_.clear(); patientVisitsLoading_=false;
    familyOptions_.clear(); rehabilitationGoals_.clear(); detailRecord_.clear();
    emit patientRecordChanged(); emit detailChanged();
}

void ApiBridge::workspaceAction(const QString &section, const QString &action, int id, const QVariantMap &fields) {
    if (!workspaceAllowed(section) || working_) return;
    QString path; QByteArray method = "POST";
    auto body = QJsonObject::fromVariantMap(fields);
    bool keyed = false;
    if (section == "handover") {
        path = workspaceEndpoints.value(section);
        if ((action == "resolve" || action == "accept") && id > 0) {
            path += "/" + QString::number(id);
            method = "PATCH";
            body = {{"state", action == "accept" ? "accepted" : "resolved"}};
        }
        else if (action == "create") keyed = true;
        else return;
    } else if (section == "families" && action == "create") path = workspaceEndpoints.value(section);
    else if (section == "waiting") {
        path = workspaceEndpoints.value(section);
        if (action == "create") {}
        else if (id > 0 && (action == "offered" || action == "cancelled")) {
            path += "/" + QString::number(id); method = "PATCH";
            body = {{"version", body.value("version")}, {"status", action}};
        } else if (id > 0 && action == "book") path += "/" + QString::number(id) + "/book";
        else return;
    } else if (section == "supervisions") {
        path = workspaceEndpoints.value(section);
        if (action == "edit" && id > 0) { path += "/" + QString::number(id); method = "PATCH"; }
        else if (action != "create") return;
    } else if (section == "messages" && action == "create") { path = workspaceEndpoints.value(section); keyed = true; }
    else if (section == "tv" && action == "call") path = "/api/tv/call";
    else if (section == "kioskQueue" && id > 0 && (action == "called" || action == "done")) {
        path = workspaceEndpoints.value(section); method = "PATCH";
        body = {{"id", id}, {"status", action}};
    }
    else if (section == "patient" && id > 0) {
        const int patientId = patientRecord_.value("id").toInt();
        if (patientId <= 0) return;
        const QString patientPath = "/api/patients/" + QString::number(patientId);
        if (action == "edit" && id == patientId) { path = patientPath; method = "PATCH"; }
        else if (action == "course-open" && id == patientId) path = patientPath + "/courses";
        else if (action == "course-close") {
            bool found = false;
            for (const auto &row : patientRecord_.value("courses").toList()) if (row.toMap().value("id").toInt() == id) found = true;
            if (!found) return;
            path = "/api/courses/" + QString::number(id); method = "PATCH";
        } else if (action == "document" && id == patientId) path = patientPath + "/documents";
        else if (action == "discharge" && role_ == "admin") { path = "/api/discharges"; body.insert("patient_id", patientId); }
        else if (action == "referral") path = patientPath + "/referrals";
        else if (action == "note" && role_ == "admin") { path = "/api/admin-notes"; body.insert("patient_id", patientId); }
        else return;
    } else if (section == "recovery" && action == "resolve" && id > 0 && detailRecord_.value("id").toInt() == id) {
        path = "/api/admin/recovery/" + QString::number(id);
        body.insert("revision", QJsonValue::fromVariant(detailRecord_.value("revision")));
        body.insert("draft_version", QJsonValue::fromVariant(detailRecord_.value("draft_version")));
    } else return;
    if (keyed) {
        QJsonObject fingerprint = body; fingerprint.insert("_path", path);
        if (fingerprint != mutationBody_) { mutationBody_ = fingerprint; mutationKey_ = QUuid::createUuid().toString(QUuid::WithoutBraces); }
        body.insert("client_key", mutationKey_);
    }
    working_ = true; error_.clear(); emit stateChanged();
    request(method, path, body, [this, section](const QJsonValue &) {
        working_ = false; mutationBody_ = {}; mutationKey_.clear();
        notify("Зміни збережено."); emit operationCompleted("workspace");
        if (section == "patient") openPatient(patientRecord_.value("id").toInt());
        else if (workspaceSection_ == section) loadWorkspace(section, workspaceQuery_, workspaceFrom_, workspaceTo_);
        refresh();
    });
}

void ApiBridge::openDetail(const QString &kind, int id) {
    QString path;
    if (kind == "recovery" && workspaceAllowed("recovery") && id > 0) path = "/api/admin/recovery/" + QString::number(id);
    else if (kind == "family" && workspaceAllowed("families") && id > 0) path = "/api/patient-directory?status=all&page_size=100&family_id=" + QString::number(id);
    else if (kind == "documents" && workspaceAllowed("patient") && id == patientRecord_.value("id").toInt() && id > 0)
        path = "/api/patients/" + QString::number(id) + "/documents";
    else return;
    const int generation = ++detailGeneration_;
    detailRecord_.clear(); emit detailChanged();
    request("GET", path, {}, [this, generation, kind](const QJsonValue &value) {
        if (generation != detailGeneration_) return;
        detailRecord_ = kind == "documents" ? QVariantMap{{"documents",value.toArray().toVariantList()}} : value.toObject().toVariantMap();
        emit detailChanged();
    });
}
void ApiBridge::saveDocument(const QVariantMap &fields, const QUrl &scanFile) {
    if (!workspaceAllowed("patient") || working_) return;
    QVariantMap body = fields;
    if (body.value("source").toString()=="paper_scan") for (const auto &entry:consentPolicy_.value("templates").toList()) {
        const auto rule=entry.toMap();
        if(rule.value("document_type")==body.value("document_type") && rule.value("content").toString().size()>=20) {body.insert("consent_version",rule.value("version"));body.insert("content",rule.value("content"));body.insert("title",rule.value("title"));}
    }
    if (body.value("source").toString() == "paper_scan") {
        if (!scanFile.isLocalFile()) return issue("Оберіть зображення документа на цьому ПК.");
        QFile file(scanFile.toLocalFile());
        if (!file.open(QIODevice::ReadOnly) || file.size() > 4400000) return issue("Оберіть PNG або JPEG до 4 МБ.");
        QImageReader reader(&file); reader.setAutoTransform(true);
        const auto dimensions = reader.size();
        if (!dimensions.isValid() || qint64(dimensions.width()) * dimensions.height() > 24000000 ||
            (reader.format() != "png" && reader.format() != "jpeg")) return issue("Потрібне зображення PNG або JPEG до 24 мегапікселів.");
        const QImage image = reader.read();
        if (image.isNull()) return issue("Не вдалося прочитати зображення документа.");
        QByteArray bytes; QBuffer buffer(&bytes); buffer.open(QIODevice::WriteOnly);
        if (!image.save(&buffer, "JPEG", 90) || bytes.size() > 4400000) return issue("Зменште розмір зображення документа.");
        const QString encoded = "data:image/jpeg;base64," + QString::fromLatin1(bytes.toBase64());
        file.seek(0);
        const QString mime = reader.format() == "png" ? "image/png" : "image/jpeg";
        body.insert("scan_data", encoded);
        body.insert("original_data", "data:" + mime + ";base64," + QString::fromLatin1(file.readAll().toBase64()));
    }
    workspaceAction("patient", "document", patientRecord_.value("id").toInt(), body);
}
void ApiBridge::changePassword(const QString &current, const QString &next) {
    if (!authenticated() || working_) return;
    if (current.isEmpty() || next.isEmpty() || current == next) return issue("Вкажіть поточний та інший новий пароль.");
    working_ = true; error_.clear(); emit stateChanged();
    request("POST", "/api/account/password", {{"current_password",current},{"new_password",next}}, [this](const QJsonValue &) {
        clearSession(); notify("Пароль змінено. Увійдіть з новим паролем."); emit operationCompleted("password");
    });
}

void ApiBridge::exportDischarge(const QUrl &url, int id) {
    if (!authenticated() || (role_ != "admin" && role_ != "director") || !url.isLocalFile()) return;
    QVariantMap record;
    for (const auto &row : dischargeRows_) if (row.toMap().value("id").toInt() == id) record = row.toMap();
    if (record.isEmpty()) return issue("Відкрийте актуальний список виписок.");
    const QString file = url.toLocalFile();
    request("GET", "/api/settings/center", {}, [this, file, record](const QJsonValue &value) {
        const auto center = value.toObject().toVariantMap();
        const auto escape = CarePdf::text;
        const bool approved = record.value("workflow_status").toString() == "approved";
        QString html = CarePdf::centerHeader(center);
        html += "<h1>Виписка № " + escape(record.value("document_no")) + "</h1>";
        if (!approved) html += "<p style='color:#8C3632;font-weight:bold'>ЧЕРНЕТКА · НЕ ПОГОДЖЕНО</p>";
        html += "<p><b>Пацієнт:</b> " + escape(record.value("patient_name")) + "<br><b>Номер картки:</b> " + escape(record.value("patient_no_snapshot")) + "<br><b>Дата народження:</b> " + escape(record.value("patient_dob")) + "<br><b>Період:</b> " + escape(record.value("date_from")) + " — " + escape(record.value("date_to")) + "</p>";
        const QList<QPair<QString,QString>> sections{{"Підсумок","summary"},{"Динаміка","dynamics"},{"Рекомендації","recommendations"},{"Подальший супровід","followup"}};
        for (const auto &section : sections) html += "<h3>" + section.first + "</h3><p>" + escape(record.value(section.second)) + "</p>";
        html += "<br><p>Психолог: " + escape(record.value("psychologist_name")) +
                " __________________</p><p>Керівник: " + escape(record.value("approved_by_name")) +
                " __________________</p>";
        const auto signatory = center.value("discharge_signatory").toString().trimmed();
        if (!signatory.isEmpty() && signatory != record.value("approved_by_name").toString())
            html += "<p>Підписант виписки: " + escape(signatory) + " __________________</p>";
        html += "<p style='font-size:9pt'>Редакція " + escape(record.value("revision")) +
                " · " + escape(record.value("created")) + "</p>" + CarePdf::centerFooter(center);
        const auto title = "Lemvori Care · " + record.value("document_no").toString();
        if (!CarePdf::save(QUrl::fromLocalFile(file), title, html)) return issue("Не вдалося зберегти PDF-виписку.");
        notify("PDF-виписку збережено.");
    });
}

namespace {
QVariantMap paperImages(const QUrl &source){
 if(!source.isLocalFile())throw std::runtime_error("Оберіть локальний PNG або JPEG.");
 QFile file(source.toLocalFile());
 if(!file.open(QIODevice::ReadOnly)||file.size()>4400000)throw std::runtime_error("Зображення має бути до 4 МБ.");
 QImageReader reader(&file);reader.setAutoTransform(true);const auto size=reader.size();const auto format=reader.format();
 if(!size.isValid()||qint64(size.width())*size.height()>24000000||(format!="png"&&format!="jpeg"))throw std::runtime_error("Потрібен PNG або JPEG до 24 мегапікселів.");
 const auto image=reader.read();if(image.isNull())throw std::runtime_error("Зображення пошкоджене.");
 QByteArray data;QBuffer buffer(&data);buffer.open(QIODevice::WriteOnly);
 if(!image.save(&buffer,"JPEG",90)||data.size()>4400000)throw std::runtime_error("Зменште розмір зображення.");
 file.seek(0);
 return {{"scan_data","data:image/jpeg;base64,"+QString::fromLatin1(data.toBase64())},
 {"original_data",QString("data:image/%1;base64,").arg(format=="png"?"png":"jpeg")+QString::fromLatin1(file.readAll().toBase64())}};
}
}
void ApiBridge::loadCenterConfiguration(){
 if(!authenticated())return;
 request("GET","/api/settings/center",{},[this](const QJsonValue&value){centerConfiguration_=value.toObject().toVariantMap();emit configurationChanged();},true);
 request("GET","/api/center/modules",{},[this](const QJsonValue&value){auto data=value.toObject();centerModules_=data.value("modules").toArray().toVariantList();licenseStatus_=data.value("license").toObject().toVariantMap();emit configurationChanged();},true);
 if(role_=="admin"||role_=="reception")request("GET","/api/consent-policy",{},[this](const QJsonValue&value){consentPolicy_=value.toObject().toVariantMap();emit configurationChanged();},true);
}
void ApiBridge::loadSubscription() {
    if (!adminEdition_ || role_ != "admin" || !authenticated() || working_) return;
    request("GET", "/api/subscription", {}, [this](const QJsonValue &value) {
        const auto next = value.toObject().toVariantMap();
        if (subscription_ == next) return;
        const auto previous = subscription_.value("access");
        subscription_ = next;
        emit configurationChanged();
        if (subscription_.value("access") != previous) loadCenterConfiguration();
    }, true, [this](const QString &why) {
        if (subscription_.value("fetch_error").toString() == why) return;
        subscription_.insert("fetch_error", why);
        emit configurationChanged();
    });
}

bool ApiBridge::localSubscriptionTools() const {
    return localDatabaseTools() && QUrl(origin_).port()==8443 &&
           QFileInfo("/usr/bin/pkexec").isExecutable();
}

void ApiBridge::configureSubscriptionHub(const QString &address) {
    if (!adminEdition_ || role_ != "admin" || !authenticated() || working_) return;
    if (!localSubscriptionTools())
        return setLicenseFeedback("Налаштуйте адресу в Lemvori Care Admin на Linux-сервері.", true);
    const QUrl url(address.trimmed(), QUrl::StrictMode);
    if (!url.isValid() || url.scheme()!="https" || url.host().isEmpty() || !url.userInfo().isEmpty() ||
        url.hasFragment() || url.hasQuery() || (!url.path().isEmpty() && url.path()!="/"))
        return setLicenseFeedback("Вкажіть HTTPS-адресу Company Control без шляху, наприклад https://control.example.com.", true);
    const QString origin = url.toString(QUrl::RemovePath | QUrl::FullyEncoded);
    const auto generation = sessionGeneration_;
    auto *process = new QProcess(this);
    working_ = true;
    clearLicenseFeedback();
    emit stateChanged();
    connect(process, &QProcess::errorOccurred, this, [this, process, generation](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart) return;
        process->deleteLater();
        if (generation != sessionGeneration_) return;
        working_ = false;
        setLicenseFeedback("Системне підтвердження не запустилося. Використайте команду на Linux-сервері.", true);
        emit stateChanged();
    });
    connect(process, &QProcess::finished, this, [this, process, generation](int code, QProcess::ExitStatus status) {
        process->deleteLater();
        if (generation != sessionGeneration_) return;
        working_ = false;
        emit stateChanged();
        if (status != QProcess::NormalExit || code != 0) {
            setLicenseFeedback(code==126 ? "Налаштування скасовано." : "Адресу не вдалося зберегти. Перевірте адресу і службу підписки.", true);
            return;
        }
        startSubscription();
    });
    process->start("/usr/bin/pkexec", {"/usr/local/sbin/lemvori-carectl", "subscription-hub", origin});
}

void ApiBridge::copySubscriptionCode() {
    const auto code = subscription_.value("code").toString();
    if (role_ == "admin" && code.size() == 8 &&
        subscription_.value("pair_expires").toLongLong() > QDateTime::currentSecsSinceEpoch())
        QGuiApplication::clipboard()->setText(code);
}

void ApiBridge::startSubscription() {
    if (!adminEdition_ || role_ != "admin" || !authenticated() || working_) return;
    working_ = true;
    emit stateChanged();
    request("POST", "/api/subscription", {}, [this](const QJsonValue &value) {
        working_ = false;
        subscription_ = value.toObject().toVariantMap();
        setLicenseFeedback({});
        emit stateChanged();
        emit configurationChanged();
    }, true, [this](const QString &why) {
        working_ = false;
        setLicenseFeedback(why, true);
        emit stateChanged();
    });
}

void ApiBridge::setLicenseFeedback(const QString &text, bool failed) {
    licenseError_ = failed ? text : QString();
    licenseNotice_ = failed ? QString() : text;
    emit licenseFeedbackChanged();
}
void ApiBridge::clearLicenseFeedback() { setLicenseFeedback(QString()); }

void ApiBridge::importLicense(const QUrl &url) {
    if (!adminEdition_ || role_!="admin" || working_) return;
    if (!url.isLocalFile()) return setLicenseFeedback("Оберіть локальний файл ліцензії.",true);
    QFile file(url.toLocalFile());
    if (!file.open(QIODevice::ReadOnly) || file.size()>65536)
        return setLicenseFeedback("Не вдалося прочитати файл ліцензії.",true);
    activateLicenseText(QString::fromUtf8(file.readAll()));
}
void ApiBridge::activateLicenseText(const QString &signedJson) {
    if (!adminEdition_ || role_!="admin" || working_) return;
    const QByteArray bytes=signedJson.trimmed().toUtf8();
    if (bytes.isEmpty() || bytes.size()>65536)
        return setLicenseFeedback("Оберіть підписану ліцензію Lemvori Control.",true);
    QJsonParseError parse{};
    const auto document=QJsonDocument::fromJson(bytes,&parse);
    if (parse.error!=QJsonParseError::NoError || !document.isObject() ||
        document.object().value("format").toString()!="quremed.solvia.license" ||
        !document.object().value("payload").isString() || !document.object().value("signature").isString())
        return setLicenseFeedback("Потрібен файл .lemvori-license із підписом. Файл PEM використовується окремо для ключа видавця.",true);
    // Cached UI metadata can lag behind local publisher-key provisioning.
    // Only the server decides whether this signed envelope is acceptable.
    working_=true; clearLicenseFeedback(); emit stateChanged();
    request("POST","/api/license",document.object(),[this](const QJsonValue &result){
        const auto verified=result.toObject();
        if (verified.contains("status")) {licenseStatus_=verified.toVariantMap();emit configurationChanged();}
        working_=false; setLicenseFeedback("Підпис перевірено сервером. Ліцензію активовано.");
        emit stateChanged();loadCenterConfiguration();emit operationCompleted("license");
    },true,[this](const QString &why){working_=false;setLicenseFeedback(why,true);emit stateChanged();loadCenterConfiguration();});
}
bool ApiBridge::publisherKeyToolsAvailable() const {
    const auto host=QUrl(origin_).host();
    return adminEdition_ && (host=="127.0.0.1" || host=="localhost" || host=="::1") &&
        QFileInfo("/usr/local/sbin/lemvori-carectl").isExecutable() &&
        QFileInfo("/usr/lib/lemvori-care/install-publisher-key").isExecutable();
}
QVariantMap ApiBridge::publisherKeyInfo(const QUrl &url) {
    if (!adminEdition_ || role_!="admin" || working_ || !url.isLocalFile()) return {};
    QFile file(url.toLocalFile());
    if (!QFileInfo(file).isFile() || QFileInfo(file).isSymLink() || !file.open(QIODevice::ReadOnly) || file.size()>16384) {
        setLicenseFeedback("Не вдалося прочитати відкритий ключ видавця.",true);return {};
    }
    const auto content=file.read(16385);
    if (content.size()>16384 || file.error()!=QFile::NoError) {
        setLicenseFeedback("Файл ключа змінився або не може бути прочитаний.",true);return {};
    }
    const auto pem=QString::fromUtf8(content);
    const auto match=QRegularExpression("^\\s*-----BEGIN PUBLIC KEY-----\\s*([A-Za-z0-9+/=\\r\\n]+)\\s*-----END PUBLIC KEY-----\\s*$").match(pem);
    const auto der=match.hasMatch()?QByteArray::fromBase64(match.captured(1).toLatin1()):QByteArray();
    if (der.size()!=44 || !der.startsWith(QByteArray::fromHex("302a300506032b6570032100"))) {
        setLicenseFeedback("Оберіть відкритий Ed25519 ключ (PUBLIC KEY) з Lemvori Control. Приватний ключ залишається у видавця.",true);return {};
    }
    clearLicenseFeedback();
    return {{"name",QFileInfo(file).fileName()},{"file",url},
            {"fingerprint",QString::fromLatin1(QCryptographicHash::hash(der,QCryptographicHash::Sha256).toHex())}};
}
void ApiBridge::installPublisherKey(const QUrl &url, const QString &fingerprint) {
    if (!adminEdition_ || role_!="admin" || working_) return;
    if (!publisherKeyToolsAvailable())
        return setLicenseFeedback("Налаштуйте ключ у Lemvori Care Admin на Linux-сервері, підключеному через https://localhost:8443.",true);
    const auto info=publisherKeyInfo(url);
    if (info.isEmpty()) return;
    if (fingerprint.isEmpty() || info.value("fingerprint").toString()!=fingerprint)
        return setLicenseFeedback("Файл ключа змінився після підтвердження. Виберіть його знову.",true);
    auto *process=new QProcess(this);
    const int session=sessionGeneration_;
    working_=true;databaseWorking_=true;setLicenseFeedback("Підтвердьте налаштування ключа у системному вікні. Сервер буде перезапущено.");emit stateChanged();
    connect(process,&QProcess::errorOccurred,this,[this,process,session](QProcess::ProcessError error){
        if(error!=QProcess::FailedToStart)return;
        process->deleteLater();databaseWorking_=false;
        if(session!=sessionGeneration_)return;
        working_=false;setLicenseFeedback("Не вдалося відкрити системне підтвердження. Перевірте наявність pkexec.",true);emit stateChanged();
    });
    connect(process,&QProcess::finished,this,[this,process,session](int code,QProcess::ExitStatus status){
        const auto details=QString::fromUtf8(process->readAllStandardError()).trimmed().left(1000);
        process->deleteLater();databaseWorking_=false;
        if(session!=sessionGeneration_)return;
        working_=false;
        if(status!=QProcess::NormalExit || code!=0)
            setLicenseFeedback(code==126?"Налаштування скасовано.":"Ключ не налаштовано. "+details,true);
        else {
            setLicenseFeedback("Ключ видавця налаштовано. Тепер відкрийте файл ліцензії .lemvori-license.");
            emit operationCompleted("publisher-key");
            QTimer::singleShot(1800,this,[this,session]{if(session==sessionGeneration_)loadCenterConfiguration();});
        }
        emit stateChanged();
    });
    process->start("/usr/bin/pkexec",{"/usr/lib/lemvori-care/install-publisher-key",url.toLocalFile(),fingerprint});
}
void ApiBridge::saveCenterModules(const QVariantList&enabled){
 if(!adminEdition_||role_!="admin"||working_)return;
 working_=true;error_.clear();emit stateChanged();
 request("PATCH","/api/center/modules",{{"enabled",QJsonArray::fromVariantList(enabled)}},[this](const QJsonValue&){working_=false;notify("Модулі центру налаштовано.");loadCenterConfiguration();emit operationCompleted("modules");});
}
void ApiBridge::saveConsentPolicy(const QVariantMap&policy){
 if(!adminEdition_||role_!="admin"||working_)return;
 working_=true;error_.clear();emit stateChanged();
 request("PATCH","/api/consent-policy",QJsonObject::fromVariantMap(policy),[this](const QJsonValue&value){working_=false;consentPolicy_=value.toObject().toVariantMap();emit configurationChanged();notify("Правила та версії згод збережено.");emit operationCompleted("consent-policy");});
}
void ApiBridge::exportBlankForm(const QUrl &file, const QString &formId) {
 if (!adminEdition_ || role_ != "admin" || !file.isLocalFile() || working_) return;
 if (centerConfiguration_.isEmpty()) return issue("Спочатку завантажте дані центру.");
 const QStringList all{
  "patient_request","informed_consent","data_processing","center_rules",
  "family_consent","referral","visit_sheet","consultation_attendance","refusal","handover"};
 if(!all.contains(formId))return issue("Невідомий тип бланка.");
 const QHash<QString,QString> titles{
  {"patient_request","Заява на отримання послуг"},
  {"informed_consent","Інформована згода"},
  {"data_processing","Згода на обробку персональних даних"},
  {"center_rules","Ознайомлення з правилами центру"},
  {"family_consent","Згода на сімейну консультацію"},
  {"referral","Направлення до спеціаліста"},
  {"visit_sheet","Лист відвідування"},
  {"consultation_attendance","Підтвердження проведення консультації"},
  {"refusal","Заява про відмову"},
  {"handover","Акт передачі зміни"}};
 const QString title=titles.value(formId);
 const QString line="____________________________________________________________________";
 const QString metadata="<p><b>Номер документа:</b> ____________________ &nbsp; "
                        "<b>Дата:</b> ____________________</p>";
 QString html="<html><body style='font-family:Sans Serif;color:#11212D;font-size:11pt'>";
 html+=CarePdf::centerHeader(centerConfiguration_);
 html+="<h1>"+CarePdf::text(title)+"</h1>"+metadata;
 html+="<p><b>Пацієнт:</b> "+line+"<br><b>Дата народження:</b> ____________________</p>";
 if (formId == "informed_consent" || formId == "data_processing" ||
     formId == "center_rules" || formId == "family_consent") {
    bool found=false;
    for(const auto &entry:consentPolicy_.value("templates").toList()) {
      const auto rule=entry.toMap();
      if(rule.value("document_type").toString()!=formId)continue;
      const auto content=rule.value("content").toString();
      if(content.trimmed().size()<20)
        return issue("Адміністратор ще не затвердив текст згоди. Збереження заборонено.");
      html+="<p><b>Редакція:</b> "+CarePdf::text(rule.value("version"))+"</p>";
      html+="<p style='line-height:160%'>"+CarePdf::text(content)+"</p>";
      found=true;break;
    }
    if(!found)return issue("Для цього бланка потрібно налаштувати згоду в розділі «Згоди пацієнтів».");
 } else if(formId=="patient_request") {
    html+="<p><b>Послуга / мета звернення:</b> "+line+"</p>";
    html+="<p><b>Коментар заявника:</b><br><br>"+line+"<br><br>"+line+"</p>";
 } else if(formId=="referral") {
    html+="<p><b>Спеціаліст / установа:</b> "+line+"</p>";
    html+="<p><b>Причина направлення:</b><br><br>"+line+"<br><br>"+line+"</p>";
 } else if(formId=="visit_sheet") {
    html+="<table width='100%' border='1' cellspacing='0' cellpadding='7'>";
    html+="<tr><th>Дата</th><th>Час</th><th>Фахівець</th><th>Підпис</th></tr>";
    for(int i=0;i<9;i++)html+="<tr><td>&nbsp;</td><td>&nbsp;</td><td>&nbsp;</td><td>&nbsp;</td></tr>";
    html+="</table>";
 } else if(formId=="consultation_attendance") {
    html+="<p><b>Дата, час, кабінет:</b> "+line+"</p>";
    html+="<p><b>Спеціаліст:</b> "+line+"</p>";
    html+="<p><b>Примітки:</b><br><br>"+line+"<br><br>"+line+"</p>";
 } else if(formId=="refusal") {
    html+="<p><b>Опис відмови (заповнює заявник):</b><br><br>"+line+"<br><br>"+line+"<br><br>"+line+"</p>";
 } else if(formId=="handover") {
    html+="<p><b>Зміна / підрозділ:</b> "+line+"</p>";
    html+="<p><b>Передані документи, матеріали й зауваження:</b><br><br>"+line+"<br><br>"+line+"<br><br>"+line+"</p>";
 }
 html+="<br><p><b>ПІБ заявника / представника:</b> "+line+"</p>";
 html+="<p><b>Підпис заявника:</b> ____________________  <b>Дата:</b> ____________</p>";
 html+="<p><b>Працівник центру:</b> "+line+"</p>";
 html+="<p><b>Підпис працівника:</b> ____________________  <b>Дата:</b> ____________</p>";
 html+="<p style='font-size:9pt;color:#4A5C6A'>"+
       CarePdf::text(centerConfiguration_.value("document_footer"))+"</p></body></html>";
 if(!CarePdf::save(file,title+" · "+centerConfiguration_.value("center_name").toString(),html))
    return issue("Не вдалося створити PDF-бланк.");
 notify("Бланк PDF збережено. Підписи ставляться на роздрукованому оригіналі.");
}

bool ApiBridge::printRegistration(const QUrl&file,const QVariantMap&fields){
 if(!requireStaffRole()||working_||centerConfiguration_.isEmpty()||consentPolicy_.isEmpty())return false;
 const auto birth=QDate::fromString(fields.value("dob").toString(),Qt::ISODate);
 if(fields.value("name").toString().trimmed().isEmpty()||fields.value("name").toString().toUtf8().size()>150||!birth.isValid()||birth<QDate(1900,1,1)||birth>QDate::currentDate()){issue("Заповніть ПІБ та дату народження перед друком.");return false;}
 const QString reference = fields == registrationSnapshot_ && !registrationReference_.isEmpty()
        ? registrationReference_ : QUuid::createUuid().toString(QUuid::WithoutBraces);
 const int session = sessionGeneration_;
 const QString header=CarePdf::centerHeader(centerConfiguration_);
 const QString footer=CarePdf::centerFooter(centerConfiguration_);
 QString html=header+"<h1>Реєстраційна картка</h1><p><b>Посилання на реєстрацію:</b> "+reference+"</p><p><b>Пацієнт:</b> "+CarePdf::text(fields.value("name"))+"<br><b>Дата народження:</b> "+CarePdf::text(fields.value("dob"))+"<br><b>Телефон:</b> "+CarePdf::text(fields.value("phone"))+"<br><b>Категорія:</b> "+CarePdf::text(fields.value("category"))+"<br><b>Стать:</b> "+CarePdf::text(fields.value("sex"))+"<br><b>Адреса:</b> "+
     CarePdf::text(fields.value("address"))+"<br><b>Джерело звернення:</b> "+
     CarePdf::text(fields.value("referral_source"))+"</p><p>Дата __________________ Підпис __________________</p>"+footer;
 for(const auto&entry:consentPolicy_.value("templates").toList()){
  auto consent=entry.toMap();if(!consent.value("required").toBool())continue;
  if(consent.value("content").toString().size()<20){issue("Адміністратор має затвердити тексти згод перед друком.");return false;}
  html+="<div style='page-break-before:always'>"+header+"<h2>"+CarePdf::text(consent.value("title"))+"</h2><p>Версія "+CarePdf::text(consent.value("version"))+" · "+reference+"</p><p>Пацієнт: "+CarePdf::text(fields.value("name"))+"<br>Дата народження: "+CarePdf::text(fields.value("dob"))+"</p><p>"+CarePdf::text(consent.value("content"))+"</p><br><p>ПІБ підписанта ______________________________</p><p>Дата __________________ Підпис __________________</p>"+footer+"</div>";
 }
 const QString title = "Реєстрація · " + fields.value("name").toString();
 if (file.isEmpty()) {
    working_ = true; emit stateChanged();
    CarePdf::preview(title, html);
    if (session != sessionGeneration_) return false;
    working_ = false;
 } else if (!CarePdf::save(file, title, html)) {
    issue("Не вдалося зберегти бланки PDF.");
    return false;
 }
 registrationSnapshot_=fields;registrationReference_=reference;emit configurationChanged();
 notify("Підпишіть роздруковані бланки й додайте скани.");
 return true;
}
void ApiBridge::registerWithConsents(const QVariantMap&fields,const QVariantList&consents,bool bookAfter){
 if(!requireStaffRole()||working_)return;
 const bool required=consentPolicy_.value("required",true).toBool();
 if(consentPolicy_.isEmpty())return issue("Завантажте правила згод центру.");
 if(required&&(registrationReference_.isEmpty()||fields!=registrationSnapshot_))return issue("Після зміни даних повторно роздрукуйте бланки та отримайте підписи.");
 QJsonArray documents;
 try{
  for(const auto&entry:consents){
   auto item=entry.toMap();if(!item.value("paper_signed").toBool()||item.value("signed_by_name").toString().trimmed().isEmpty())return issue("Перевірте підписи на папері та вкажіть підписанта.");
   QVariantMap document=paperImages(QUrl(item.value("file").toString()));
   QVariantMap rule;for(const auto&candidate:consentPolicy_.value("templates").toList())if(candidate.toMap().value("document_type")==item.value("document_type"))rule=candidate.toMap();
   if(rule.isEmpty())return issue("Невідома згода.");
   document.insert("document_type",rule.value("document_type"));document.insert("title",rule.value("title"));document.insert("content",rule.value("content"));document.insert("consent_version",rule.value("version"));
   document.insert("registration_reference",registrationReference_);document.insert("signed_patient_name",fields.value("name"));document.insert("signed_patient_dob",fields.value("dob"));
   document.insert("source","paper_scan");document.insert("status","signed");document.insert("paper_signed",true);document.insert("signed_by_name",item.value("signed_by_name"));documents.append(QJsonObject::fromVariantMap(document));
  }
 }catch(const std::exception&error){return issue(QString::fromUtf8(error.what()));}
 auto body=QJsonObject::fromVariantMap(fields);body.insert("consents",documents);
 working_=true;error_.clear();notice_.clear();emit stateChanged();
 request("POST","/api/patients",body,[this,fields,bookAfter](const QJsonValue&value){
  working_=false;registrationReference_.clear();registrationSnapshot_.clear();emit configurationChanged();notify("Пацієнта зареєстровано. Підписані згоди прикріплено до картки.");
  emit operationCompleted("patient");emit patientRegistered({{"id",value.toObject().value("id").toInt()},{"name",fields.value("name")},{"psychologist_id",fields.value("psychologist_id")}},bookAfter);searchPatients("");refresh();
 });
}
void ApiBridge::exportPatientCard(const QUrl&file,bool clinical){
 if(!workspaceAllowed("patient")||patientRecord_.isEmpty()||(clinical&&role_!="admin"))return;
 const auto&record=patientRecord_;
 QString html=CarePdf::centerHeader(centerConfiguration_)+"<h1>Картка № "+CarePdf::text(record.value("patient_no"))+"</h1><h2>"+CarePdf::text(record.value("name"))+"</h2><p>Дата народження: "+CarePdf::text(record.value("dob"))+"<br>Телефон: "+CarePdf::text(record.value("phone"))+"<br>Категорія: "+CarePdf::text(record.value("category"))+"</p>";
 for(const auto&entry:record.value("courses").toList()){auto row=entry.toMap();html+="<h3>Курс № "+CarePdf::text(row.value("course_no"))+"</h3><p>"+CarePdf::text(row.value("started_at"))+" — "+CarePdf::text(row.value("ended_at"))+" · "+CarePdf::text(row.value("psychologist"))+"</p>";}
 if(clinical){
  html+="<h2>Історія консультацій</h2>";
  for(const auto&entry:record.value("consultations").toList()){
   auto row=entry.toMap();html+="<h3>"+CarePdf::text(row.value("created"))+" · "+CarePdf::text(row.value("psychologist"))+"</h3>";
   const QList<QPair<QString,QString>> fields{{"Звернення","request_text"},{"Стан","state_text"},{"Проведена робота","work_done"},{"Нотатка","note"},{"Цілі","goals"},{"Результат","result_text"},{"Рекомендації","recommendations"},{"Подальший супровід","next_plan"}};
   for(const auto&field:fields)if(!row.value(field.second).toString().isEmpty())html+="<p><b>"+field.first+":</b> "+CarePdf::text(row.value(field.second))+"</p>";
  }
 }
 html+="<h3>Згоди та документи</h3>";
 for(const auto&entry:record.value("documents").toList()){auto row=entry.toMap();html+="<p>"+CarePdf::text(row.value("title"))+" · "+CarePdf::text(row.value("status"))+" · "+CarePdf::text(row.value("signed_at"))+" · "+CarePdf::text(row.value("signed_by_name"))+"</p>";}
 html+=CarePdf::centerFooter(centerConfiguration_);
 if(!CarePdf::save(file,"Картка · "+record.value("patient_no").toString(),html))return issue("Не вдалося зберегти PDF-картку.");notify("PDF-картку збережено.");
}

void ApiBridge::copyLicenseServerId() {
    const auto id=licenseStatus_.value("server_id").toString();
    if (role_!="admin" || id.isEmpty()) return;
    QGuiApplication::clipboard()->setText(id);
    licenseNotice_="ID сервера скопійовано.";
    emit configurationChanged();
}

void ApiBridge::copyWorkstationCode() {
    QGuiApplication::clipboard()->setText(workstationCode_);
    notify("Код робочого ПК скопійовано.");
}

void ApiBridge::unlockClinicalDrafts() {
    if (role_ != "psychologist" || !moduleEnabled("clinical") || draftStore_.ready() || draftUnlocking_) return;
    draftUnlocking_ = true;
    request("GET", "/api/clinical/desktop-draft-key", {}, [this](const QJsonValue &response) {
        draftUnlocking_ = false;
        const auto data = response.toObject();
        const QString center = QString::fromLatin1(QCryptographicHash::hash(pinnedId_.toUtf8(), QCryptographicHash::Sha256).toHex());
        if (!moduleEnabled("clinical") || !draftStore_.open(center, data.value("account_id").toInt(), QByteArray::fromHex(data.value("key").toString().toLatin1())))
            return;
        for (const auto &draft : draftStore_.entries()) updateClinicalDraftIndex(draft);
        emit clinicalDraftsChanged();
    }, true, [this](const QString &) { draftUnlocking_ = false; });
}

QVariantList ApiBridge::clinicalDrafts() const {
    return role_ == "psychologist" && moduleEnabled("clinical") ? draftIndex_ : QVariantList{};
}

QVariantMap ApiBridge::clinicalDraft(int appointment, int patient) const {
    if (role_ != "psychologist" || !moduleEnabled("clinical")) return {};
    return draftStore_.read(appointment, patient).toVariantMap();
}

void ApiBridge::updateClinicalDraftIndex(const QJsonObject &draft) {
    auto summary = draft.toVariantMap();
    for (const auto &field : {"note", "result_text", "recommendations", "client_key"}) summary.remove(field);
    for (auto &entry : draftIndex_) {
        const auto current = entry.toMap();
        if (current.value("appointment_id") == summary.value("appointment_id") &&
            current.value("patient_id") == summary.value("patient_id")) {
            entry = summary;
            return;
        }
    }
    draftIndex_.append(summary);
}

bool ApiBridge::storeClinicalDraft(int appointment, int patient, const QVariantMap &fields) {
    if (role_ != "psychologist" || !moduleEnabled("clinical") || !draftStore_.ready()) return false;
    const auto previous = draftStore_.read(appointment, patient);
    if (previous.value("pending").toBool()) return false;
    QJsonObject draft = QJsonObject::fromVariantMap(fields);
    draft.insert("appointment_id", appointment);
    draft.insert("patient_id", patient);
    draft.insert("pending", false);
    if (!draftStore_.write(draft)) return false;
    updateClinicalDraftIndex(draft);
    emit clinicalDraftsChanged();
    return true;
}

bool ApiBridge::discardClinicalDraft(int appointment, int patient) {
    if (role_ != "psychologist" || !moduleEnabled("clinical") || !draftStore_.remove(appointment, patient)) return false;
    for (auto item = draftIndex_.begin(); item != draftIndex_.end(); ++item) {
        const auto draft = item->toMap();
        if (draft.value("appointment_id").toInt() == appointment && draft.value("patient_id").toInt() == patient) {
            draftIndex_.erase(item);
            break;
        }
    }
    emit clinicalDraftsChanged();
    return true;
}

void ApiBridge::saveClinicalVisit(int appointment, int patient, const QVariantMap &fields) {
    if (role_ != "psychologist" || working_ || !moduleEnabled("clinical") || appointment<=0 || patient<=0) return;
    const auto previous = draftStore_.read(appointment, patient);
    auto draft = previous.value("pending").toBool() ? previous : QJsonObject::fromVariantMap(fields);
    if (draft.value("note").toString().trimmed().isEmpty()) return issue("Заповніть підсумок прийому.");
    if (clinicalAppointment_ != appointment || clinicalPatient_ != patient || clinicalKey_.isEmpty()) {
        clinicalAppointment_ = appointment;
        clinicalPatient_ = patient;
        clinicalKey_ = QUuid::createUuid().toString(QUuid::WithoutBraces);
    }
    if (!draft.value("pending").toBool()) {
        draft.insert("appointment_id", appointment);
        draft.insert("patient_id", patient);
        draft.insert("client_key", clinicalKey_);
        draft.insert("pending", true);
        if (draftStore_.ready()) {
            if (!draftStore_.write(draft)) return issue("Не вдалося зберегти запис на ПК. Повторіть після перевірки диска.");
            updateClinicalDraftIndex(draft);
            emit clinicalDraftsChanged();
        }
    }
    QJsonObject body;
    for (const auto &field : {"appointment_id", "patient_id", "client_key", "note", "result_text", "recommendations", "duration_minutes"})
        body.insert(field, draft.value(field));
    working_ = true;
    error_.clear();
    emit stateChanged();
    request("POST", "/api/consultations", body, [this,appointment,patient](const QJsonValue &response) {
        if (response.toObject().value("id").toInt() <= 0)
            return issue("Сервер не підтвердив консультацію. Повторіть передавання.");
        working_ = false;
        clinicalKey_.clear();
        const bool cleared = !draftStore_.ready() || discardClinicalDraft(appointment, patient);
        notify(cleared ? "Консультацію збережено в архіві зміни." :
                         "Консультацію збережено на сервері. Локальний запис залишився на ПК.");
        emit operationCompleted("clinicalVisit");
        refresh();
    });
}

void ApiBridge::loadIntakeRequests() {
    const int id=patientRecord_.value("id").toInt();
    if (id<=0 || !workspaceAllowed("patient") || !moduleEnabled("documents")) return;
    intakeRequests_.clear(); intakeServices_.clear(); emit patientRecordChanged();
    const int generation=recordGeneration_;
    request("GET",QString("/api/patients/%1/requests").arg(id),{},[this,generation](const QJsonValue &value){
        if(generation!=recordGeneration_)return;
        intakeRequests_=value.toArray().toVariantList(); emit patientRecordChanged();
    });
    request("GET","/api/services",{},[this,generation](const QJsonValue &value){
        if(generation!=recordGeneration_)return;
        for(const auto &item:value.toArray())
            if(item.toObject().value("active").toBool())intakeServices_.append(item.toVariant());
        emit patientRecordChanged();
    });
}

void ApiBridge::createIntakeRequest(const QString &service) {
    const int id=patientRecord_.value("id").toInt();
    if(id<=0||!canWrite()||working_||!moduleEnabled("documents")||service.isEmpty())return;
    if(intakeService_!=service||intakeKey_.isEmpty()){
        intakeService_=service;
        intakeKey_=QUuid::createUuid().toString(QUuid::WithoutBraces);
    }
    const int generation=recordGeneration_;
    working_=true; error_.clear(); emit stateChanged();
    request("POST",QString("/api/patients/%1/requests").arg(id),
        {{"service_code",service},{"client_key",intakeKey_}},[this,generation](const QJsonValue &value){
        working_=false; intakeKey_.clear();
        if(generation!=recordGeneration_)return;
        intakeRequests_.prepend(value.toVariant()); emit patientRecordChanged();
        notify("Заяву додано до картки пацієнта.");
    });
}

void ApiBridge::outputIntakeRequest(int id, const QUrl &file) {
    if(!workspaceAllowed("patient")||!moduleEnabled("documents"))return;
    QVariantMap record;
    for(const auto &item:intakeRequests_){
        const auto row=item.toMap();
        if(row.value("id").toInt()==id){record=row;break;}
    }
    if(record.isEmpty())return;
    const auto center=record.value("center").toMap();
    const auto number=CarePdf::text(record.value("number"));
    const QString title="Заява № "+number;
    const QString html=CarePdf::centerHeader(center)+"<h1>Заява про надання послуг</h1><p><b>№ "+
        number+"</b> · "+CarePdf::text(record.value("created"))+"</p><p><b>Картка пацієнта № "+
        CarePdf::text(record.value("patient_no"))+"</b><br>Пацієнт: "+CarePdf::text(record.value("patient_name"))+
        "<br>Дата народження: "+CarePdf::text(record.value("dob"))+"</p><p>Прошу надати послуги за напрямком: <b>"+
        CarePdf::text(record.value("service"))+"</b>.</p><p>ПІБ заявника / законного представника: _________________________________</p>"
        "<p>Підстава представництва (за потреби): ________________________________________</p>"
        "<p>Дата __________________ Підпис заявника __________________</p><p>Звернення прийняв(-ла): __________________</p>"
        "<hr><p>Lemvori Care · Внутрішня форма закладу · Редакція "+CarePdf::text(record.value("template_version"))+"</p>"
        "<p>Робота з даними та згода на допомогу оформлюються закладом окремо з урахуванням законів України "
        "№ 2297-VI, № 2801-XII і, для відповідних послуг, № 4223-IX.</p>"+CarePdf::centerFooter(center);
    if(file.isEmpty()){CarePdf::print(title,html);return;}
    if(!CarePdf::save(file,title,html))return issue("Не вдалося зберегти заяву PDF.");
    notify("Заяву PDF збережено.");
}

void ApiBridge::exportCenterRequest(const QUrl&url){
 if(!adminEdition_||role_!="admin"||!url.isLocalFile()||licenseStatus_.value("server_id").toString().isEmpty())return;
 QJsonArray modules;for(const auto&entry:centerModules_)if(entry.toMap().value("enabled").toBool())modules.append(entry.toMap().value("id").toString());
 QJsonObject request{{"format","lemvori.center-request"},{"version",1},{"server_id",licenseStatus_.value("server_id").toString()},{"center",centerConfiguration_.value("center_name").toString()},{"requested_modules",modules}};
 QSaveFile file(url.toLocalFile());if(!file.open(QIODevice::WriteOnly)||file.write(QJsonDocument(request).toJson())<0||!file.commit())return setLicenseFeedback("Не вдалося зберегти запит центру.",true);setLicenseFeedback("Запит центру збережено для Lemvori Control.");
}

void ApiBridge::openPdf(const QUrl&url){
 if(!authenticated()||!url.isLocalFile())return;
 const QFileInfo file(url.toLocalFile());if(!file.isFile()||file.suffix().compare("pdf",Qt::CaseInsensitive)!=0)return;
 if(!QDesktopServices::openUrl(url))issue("Відкрийте збережений PDF у системній програмі для друку.");
}

// Packages stay on the authenticated center server. Devices retain their own
// installation/signature checks; publication never interrupts a consultation.
void ApiBridge::loadUpdates() {
    if (!adminEdition_ || role_ != "admin" || updatesLoading_) return;
    const int generation = ++updatesGeneration_;
    updatesLoading_ = true; updatesError_.clear();
    updateReleases_.clear(); updateDevices_.clear(); emit updatesChanged();
    auto remaining = std::make_shared<int>(3);
    auto finish = [this, generation, remaining]() {
        if (generation != updatesGeneration_) return;
        if (--*remaining == 0) updatesLoading_ = false;
        emit updatesChanged();
    };
    auto failure = [this, generation, finish](const QString &message) {
        if (generation != updatesGeneration_) return;
        updatesError_ = message; finish();
    };
    request("GET", "/api/desktop-updates", {}, [this,generation,finish](const QJsonValue &value) {
        if (generation != updatesGeneration_) return;
        for (const auto &entry : value.toArray()) updateReleases_.append(entry.toObject().toVariantMap());
        finish();
    }, true, failure);
    request("GET", "/api/mobile-update", {}, [this,generation,finish](const QJsonValue &value) {
        if (generation != updatesGeneration_) return;
        auto release = value.toObject();
        if (release.value("available").toBool()) {
            release.insert("platform", "android");
            release.insert("version", release.value("version_name"));
            updateReleases_.append(release.toVariantMap());
        }
        finish();
    }, true, failure);
    request("GET", "/api/admin/devices", {}, [this,generation,finish](const QJsonValue &value) {
        if (generation != updatesGeneration_) return;
        updateDevices_ = value.toArray().toVariantList(); finish();
    }, true, failure);
}

void ApiBridge::publishUpdate(const QUrl &file, const QString &platform, const QString &version,
                              int build, const QString &notes, const QString &pilotIds) {
    if (!adminEdition_ || role_ != "admin" || working_) return;
    if (!QStringList{"android","windows","linux"}.contains(platform) || !file.isLocalFile())
        return issue("Оберіть платформу та локальний файл оновлення.");
    if (!QRegularExpression("^(0|[1-9][0-9]{0,5})\\.(0|[1-9][0-9]{0,5})\\.(0|[1-9][0-9]{0,5})$").match(version).hasMatch())
        return issue("Версія пакета: три числа, наприклад 3.13.0.");
    if (notes.size() > 3000 || (platform == "android" && build <= 0))
        return issue("Перевірте номер збірки та опис (до 3000 символів).");
    QJsonArray pilot;
    for (const auto &part : pilotIds.split(',', Qt::SkipEmptyParts)) {
        bool ok = false; const int id = part.trimmed().toInt(&ok);
        if (!ok || id <= 0 || pilot.contains(id) || pilot.size() >= 200)
            return issue("Пробна група: різні ID активних психологів через кому (до 200).");
        pilot.append(id);
    }
    QFile input(file.toLocalFile());
    const qint64 limit = (platform == "android" ? 8 : 32) * 1024 * 1024;
    if (!input.open(QIODevice::ReadOnly) || input.size() < 8 || input.size() > limit)
        return issue(platform == "android" ? "Оберіть APK до 8 МБ." : "Оберіть пакет ПК до 32 МБ.");
    const auto bytes = input.read(limit + 1);
    if (bytes.size() != input.size() || bytes.size() > limit || input.error() != QFile::NoError)
        return issue("Не вдалося прочитати пакет повністю.");
    if ((platform == "android" && !bytes.startsWith("PK")) ||
        (platform == "windows" && !bytes.startsWith("MZ")) ||
        (platform == "linux" && !(bytes.startsWith(QByteArray::fromHex("1f8b")) || bytes.startsWith("!<arch>\n"))))
        return issue("Формат пакета не відповідає платформі.");
    QJsonObject body{{"sha256",QString::fromLatin1(QCryptographicHash::hash(bytes,QCryptographicHash::Sha256).toHex())},
                     {"release_notes",notes.trimmed()}};
    const bool mobile = platform == "android";
    if (mobile) {
        body.insert("version_code",build); body.insert("version_name",version);
        body.insert("package_name","com.quremed.solvia"); body.insert("rollout_user_ids",pilot);
        body.insert("apk_base64",QString::fromLatin1(bytes.toBase64()));
    } else {
        body.insert("platform",platform); body.insert("version",version);
        body.insert("package_base64",QString::fromLatin1(bytes.toBase64()));
    }
    working_ = true; error_.clear(); emit stateChanged();
    request("POST", mobile ? "/api/mobile-update" : "/api/desktop-updates", body,
            [this](const QJsonValue &) {
        working_ = false; notify("Оновлення опубліковане на сервері центру.");
        emit operationCompleted("update"); loadUpdates();
    });
}

namespace {
QString nativePlatform() {
#ifdef Q_OS_WIN
    return "windows";
#else
    return "linux";
#endif
}
}
void ApiBridge::checkClientUpdate() {
    if (!authenticated() || working_) return;
    clientUpdate_.clear(); emit updatesChanged();
    request("GET", "/api/desktop-updates?platform=" + nativePlatform(), {}, [this](const QJsonValue &value) {
        auto release = value.toObject();
        if (release.value("available").toBool()) clientUpdate_ = release.toVariantMap();
        else notify("Адміністратор ще не опублікував пакет для цього ПК.");
        emit updatesChanged();
    });
}
void ApiBridge::downloadClientUpdate(const QUrl &file) {
    if (!authenticated() || working_ || clientUpdate_.isEmpty() || !file.isLocalFile()) return;
    const auto release = clientUpdate_;
    const auto sha = release.value("sha256").toString();
    const qint64 size = release.value("size_bytes").toLongLong();
    const QString filename = release.value("filename").toString();
    if (!QRegularExpression("^[a-f0-9]{64}$").match(sha).hasMatch() || size < 8 || size > 32*1024*1024 ||
        !(filename.endsWith(".deb") || filename.endsWith(".exe") || filename.endsWith(".tar.gz")))
        return issue("Некоректний опис пакета оновлення.");
    if (QFileInfo(file.toLocalFile()).absoluteFilePath() == QFileInfo(QCoreApplication::applicationFilePath()).absoluteFilePath())
        return issue("Збережіть інсталятор в окремий файл.");
    QNetworkRequest req(QUrl(origin_ + "/api/desktop-updates/package?platform=" + nativePlatform() + "&sha=" + sha));
    req.setRawHeader("Authorization", QByteArray("Bearer ") + token_.toUtf8());
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
    req.setTransferTimeout(120000);
    auto *reply = network_.get(req);
    const int session = sessionGeneration_;
    auto data = std::make_shared<QByteArray>();
    working_ = true; error_.clear(); emit stateChanged();
    connect(reply, &QNetworkReply::readyRead, this, [this,reply,data,size,session]() {
        if (session != sessionGeneration_ || data->size() + reply->bytesAvailable() > size) { reply->abort(); return; }
        data->append(reply->readAll());
    });
    connect(reply, &QNetworkReply::finished, this, [this,reply,data,size,sha,file,session,filename]() {
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const auto error = reply->error(); reply->deleteLater();
        if (session != sessionGeneration_) return;
        working_ = false;
        if (error != QNetworkReply::NoError || status != 200 || data->size() != size ||
            QCryptographicHash::hash(*data,QCryptographicHash::Sha256).toHex() != sha.toLatin1())
            return issue("Не вдалося перевірити пакет. Файл не збережено.");
        if ((filename.endsWith(".deb") && !data->startsWith("!<arch>\n")) ||
            (filename.endsWith(".exe") && !data->startsWith("MZ")) ||
            (filename.endsWith(".tar.gz") && !data->startsWith(QByteArray::fromHex("1f8b"))))
            return issue("Формат пакета не збігається з описом.");
        QSaveFile output(file.toLocalFile());
        if (!output.open(QIODevice::WriteOnly) || output.write(*data) != data->size() || !output.commit())
            return issue("Не вдалося зберегти інсталятор.");
        notify("Пакет перевірено й збережено. Збережіть роботу, закрийте Lemvori Care та встановіть пакет системним інсталятором.");
        emit operationCompleted("client-update");
    });
}
