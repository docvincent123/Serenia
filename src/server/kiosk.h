#pragma once

J recordArrival(DB& db, const J& actor, int appointment, int patient) {
    auto rows = db.query("UPDATE attendees SET arrived_at=?,arrived_by=? "
                         "WHERE appointment_id=? AND patient_id=? AND arrived_at='' RETURNING arrived_at",
                         {now(), actor["id"], appointment, patient});
    if (!rows.empty()) {
        if (!actor["id"].is_null()) audit(db, actor, "arrival", "appointment", appointment);
        workflowEvent(db, actor, "patient.arrived", appointment, patient);
        return rows[0]["arrived_at"];
    }
    return db.query("SELECT arrived_at FROM attendees WHERE appointment_id=? AND patient_id=?",
                    {appointment, patient})[0]["arrived_at"];
}

std::string kioskTicket(long long number) {
    auto digits = std::to_string(number);
    return "К-" + (digits.size() < 3 ? std::string(3 - digits.size(), '0') : "") + digits;
}

J kioskTicketResult(const J& row) {
    return {{"ticket", kioskTicket(row["number"].get<long long>())},
            {"status", row["status"]}, {"destination", row["destination"]}};
}

std::string activeKioskQueue() {
    return " FROM kiosk_queue q "
           "LEFT JOIN appointments a ON a.id=q.appointment_id "
           "LEFT JOIN attendees t ON t.appointment_id=q.appointment_id AND t.patient_id=q.patient_id "
           "WHERE q.day=?::date AND q.status<>'done' AND "
           "(q.appointment_id IS NULL OR (a.status IN ('scheduled','confirmed') AND substr(a.start,1,10)=q.day::text "
           "AND t.visit_status='' AND t.started_at='' AND NOT EXISTS("
           "SELECT 1 FROM consultations c WHERE c.appointment_id=q.appointment_id AND c.patient_id=q.patient_id)))";
}

J kioskDevices(DB& db, const J& user, const httplib::Request& req, const J& body) {
    allow(user, {"admin"});
    if (req.method == "GET") return db.query(
        "SELECT id,name,created,last_seen,(COALESCE(NULLIF(last_seen,'')::timestamp>=?::timestamp-interval '45 seconds',FALSE) "
        "AND revoked_at='') online,revoked_at FROM kiosk_devices ORDER BY (revoked_at='') DESC,id DESC",
        {now()});
    if (req.method == "DELETE") {
        const auto id = num(body, "id");
        auto rows = db.query("UPDATE kiosk_devices SET revoked_at=? WHERE id=? AND revoked_at='' RETURNING id", {now(), id});
        if (!rows.empty()) audit(db, user, "revoke", "kiosk", id);
        return {{"ok", true}};
    }
    check(req.method == "POST", "Метод не дозволений", 405);
    const auto token = randomToken();
    const auto row = db.query("INSERT INTO kiosk_devices(name,token_hash,created) VALUES(?,?,?) RETURNING id",
                              {str(body,"name",120), digest(token), now()})[0];
    audit(db, user, "pair", "kiosk", row["id"].get<int>());
    return {{"id", row["id"]}, {"token", token}};
}

J kioskVisitCode(DB& db, const J& user, const httplib::Request& req, const J& body, int appointment) {
    allow(user, {"admin", "reception"});
    check(req.method == "POST", "Метод не дозволений", 405);
    const auto patient = num(body, "patient_id");
    getPatient(db, user, patient);
    const auto rows = db.query(
        "SELECT a.start FROM appointments a JOIN attendees t ON t.appointment_id=a.id "
        "WHERE a.id=? AND t.patient_id=? AND a.\"end\">=? AND a.status IN ('scheduled','confirmed') "
        "AND t.arrived_at='' AND t.visit_status='' FOR UPDATE OF a,t",
        {appointment, patient, now().substr(0, 16)});
    check(!rows.empty(), "Код доступний для запланованого прийому без відмітки прибуття", 409);
    const auto code = randomToken().substr(0, 12);
    db.query("INSERT INTO kiosk_visit_codes(appointment_id,patient_id,code_hash,visit_start) VALUES(?,?,?,?) "
             "ON CONFLICT(appointment_id,patient_id) DO UPDATE SET code_hash=EXCLUDED.code_hash,visit_start=EXCLUDED.visit_start",
             {appointment, patient, digest(code), rows[0]["start"]});
    audit(db, user, "issue_kiosk_code", "appointment", appointment);
    return {{"code", code}};
}

J kioskQueueForStaff(DB& db, const J& user, const httplib::Request& req, const J& body) {
    allow(user, {"admin", "reception"});
    const auto day = now().substr(0, 10);
    const auto source = activeKioskQueue();
    if (req.method == "GET") {
        auto rows = db.query("SELECT q.id,q.number,q.appointment_id,q.patient_id,q.status,q.destination,q.created,"
                             "(SELECT name FROM patients WHERE id=q.patient_id) patient" +
                             source + " ORDER BY q.number", {day});
        for (auto& row : rows) row["ticket"] = kioskTicket(row["number"].get<long long>());
        return rows;
    }
    check(req.method == "PATCH", "Метод не дозволений", 405);
    const auto id = num(body, "id");
    const auto status = str(body, "status", 7);
    check(status == "called" || status == "done", "Оберіть дію для талона");
    auto rows = db.query("SELECT q.appointment_id,q.patient_id,q.status,(SELECT name FROM rooms WHERE id=a.room_id) room" +
                         source + " AND q.id=? FOR UPDATE OF q", {day, id});
    if (rows.empty() && status == "done" &&
        !db.query("SELECT 1 FROM kiosk_queue WHERE id=? AND day=?::date AND status='done'", {id, day}).empty())
        return {{"ok", true}};
    check(!rows.empty(), "Талон уже закрито або він недоступний", 409);
    const auto& row = rows[0];
    if (row["status"] == status) return {{"ok", true}};
    const auto destination = row["room"].is_null() ? J("Реєстратура") : row["room"];
    db.query("UPDATE kiosk_queue SET status=?,destination=?,called_at=? WHERE id=?",
             {status, destination, status == "called" ? now() : "", id});
    if (status == "called" && !row["appointment_id"].is_null())
        workflowEvent(db, user, "patient.called", row["appointment_id"].get<int>(), row["patient_id"].get<int>());
    audit(db, user, status, "kiosk_ticket", id);
    return {{"ok", true}};
}

J kioskPublic(DB& db, const httplib::Request& req, const J& body) {
    check(centerModuleEnabled(db, "appointments", centerAccess(db)), "Кіоск тимчасово недоступний", 403);
    const auto bearer = req.get_header_value("Authorization");
    check(bearer.size() == 71 && bearer.starts_with("Bearer "), "Підключіть кіоск", 401);
    const auto devices = db.query("SELECT id FROM kiosk_devices WHERE token_hash=? AND revoked_at='' FOR UPDATE",
                                  {digest(bearer.substr(7))});
    check(!devices.empty(), "Доступ кіоску відкликано або ключ недійсний", 401);
    const auto device = devices[0]["id"];
    db.query("UPDATE kiosk_devices SET last_seen=? WHERE id=?", {now(), device});
    const auto day = now().substr(0, 10);
    if (req.path == "/api/kiosk/board") {
        check(req.method == "GET", "Метод не дозволений", 405);
        const auto rows = db.query("SELECT q.number,q.status,q.destination" + activeKioskQueue() +
                                   " AND q.status='called' ORDER BY q.called_at DESC,q.number DESC LIMIT 5", {day});
        J tickets = J::array();
        for (const auto& row : rows) tickets.push_back(kioskTicketResult(row));
        return {{"called", tickets}};
    }
    check(req.method == "POST", "Метод не дозволений", 405);
    db.query("SELECT pg_advisory_xact_lock(471305)");
    check(!db.query("SELECT 1 FROM shift_days WHERE shift_date=? AND closed_at IS NULL", {day}).empty(),
          "Робочу зміну ще не відкрито. Зверніться до реєстратури.", 423);
    J appointment, patient, clientKey;
    if (req.path == "/api/kiosk/walk-in") {
        const auto key = str(body, "client_key", 80);
        check(std::regex_match(key, std::regex("[0-9a-f]{32}")), "Некоректний номер запиту");
        auto previous = db.query("SELECT number,status,destination FROM kiosk_queue WHERE day=?::date AND device_id=? AND client_key=?",
                                 {day, device, key});
        if (!previous.empty()) return kioskTicketResult(previous[0]);
        check(db.query("SELECT count(*) n FROM kiosk_queue WHERE day=?::date AND device_id=? AND appointment_id IS NULL "
                       "AND created::timestamp>=?::timestamp-interval '1 minute'", {day, device, now()})[0]["n"].get<int>() < 12,
              "Забагато нових талонів. Зверніться до реєстратури.", 429);
        clientKey = key;
    } else {
        const auto code = str(body,"code",12);
        if (!std::regex_match(code, std::regex("[0-9a-f]{12}"))) throw Error(400, "Введіть 12 символів коду з талона");
        const auto rows = db.query(
            "SELECT a.id,t.patient_id,t.started_at,EXISTS(SELECT 1 FROM consultations c WHERE c.appointment_id=a.id AND c.patient_id=t.patient_id) completed "
            "FROM kiosk_visit_codes k JOIN appointments a ON a.id=k.appointment_id "
            "JOIN attendees t ON t.appointment_id=k.appointment_id AND t.patient_id=k.patient_id "
            "WHERE k.code_hash=? AND a.start=k.visit_start AND substr(a.start,1,10)=? AND t.visit_status='' "
            "AND a.status IN ('scheduled','confirmed') FOR UPDATE OF a,t", {digest(code), day});
        check(!rows.empty(), "Код недійсний для сьогоднішнього прийому. Зверніться до реєстратури.", 404);
        appointment = rows[0]["id"];
        patient = rows[0]["patient_id"];
        const auto previous = db.query("SELECT number,status,destination FROM kiosk_queue "
                                       "WHERE day=?::date AND appointment_id=? AND patient_id=?", {day, appointment, patient});
        if (!previous.empty()) return kioskTicketResult(previous[0]);
        check(rows[0]["started_at"] == "" && !rows[0]["completed"].get<bool>(),
              "Прийом уже розпочався або завершився", 409);
        recordArrival(db, {{"id", nullptr}, {"name", "Lemvori Kiosk"}},
                      appointment.get<int>(), patient.get<int>());
    }
    const auto number = db.query("INSERT INTO kiosk_daily_numbers(day,last_number) VALUES(?::date,1) "
                                 "ON CONFLICT(day) DO UPDATE SET last_number=kiosk_daily_numbers.last_number+1 RETURNING last_number",
                                 {day})[0]["last_number"];
    const auto row = db.query(
        "INSERT INTO kiosk_queue(day,number,device_id,client_key,appointment_id,patient_id,created) "
        "VALUES(?::date,?,?,?,?,?,?) RETURNING number,status,destination",
        {day, number, device, clientKey, appointment, patient, now()})[0];
    return kioskTicketResult(row);
}
