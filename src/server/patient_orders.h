#pragma once

J patientOrders(DB& db, const J& user, const httplib::Request& request, const J& body, int patientId,
                int orderId, int attachmentId, bool attachments) {
    allow(user, {"admin", "psychologist"});
    getPatient(db, user, patientId);
    const auto access = centerAccess(db);
    check(centerModuleEnabled(db, "clinical", access), "Клінічний модуль вимкнено", 403);
    const bool documents = centerModuleEnabled(db, "documents", access) &&
        (user["role"] == "admin" ||
         db.query("SELECT 1 FROM user_module_blocks WHERE user_id=? AND module='documents'", {user["id"]}).empty());
    const auto& method = request.method;

    if (attachments) {
        check(documents, "Вкладення недоступні", 403);
        check(!db.query("SELECT id FROM patient_orders WHERE id=? AND patient_id=?", {orderId, patientId}).empty(),
              "Призначення не знайдено", 404);
        if (method == "GET" && attachmentId) {
            auto rows = db.query("SELECT name,media_type,contents FROM patient_order_attachments WHERE order_id=? AND id=?",
                                 {orderId, attachmentId});
            check(!rows.empty(), "Вкладення не знайдено", 404);
            audit(db, user, "read_attachment", "patient_order", orderId);
            return rows[0];
        }
        check(method == "POST" && !attachmentId, "Метод не дозволений", 405);
        const auto name = str(body, "name", 240);
        check(name.find_first_of("/\\\r\n") == std::string::npos, "Некоректна назва файла");
        const auto media = str(body, "media_type", 32);
        const auto data = str(body, "contents", 1900000);
        if (media == "image/png" || media == "image/jpeg") {
            imageData("data:" + media + ";base64," + data);
        } else {
            check(media == "application/pdf", "Оберіть PDF, PNG або JPEG");
            const auto padding = data.find('=');
            check(data.size() % 4 == 0 && data.starts_with("JVBERi0") &&
                  data.find_first_not_of("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=") == std::string::npos &&
                  (padding == std::string::npos ||
                   (padding >= data.size() - 2 && data.find_first_not_of('=', padding) == std::string::npos)),
                  "Некоректний PDF");
        }
        const auto hash = digest(data);
        auto created = db.query(
            "INSERT INTO patient_order_attachments(order_id,name,media_type,contents,fingerprint) "
            "VALUES(?,?,?,?,?) ON CONFLICT(order_id,name,fingerprint) DO NOTHING RETURNING id",
            {orderId, name, media, data, hash});
        if (created.empty()) return db.query(
            "SELECT id FROM patient_order_attachments WHERE order_id=? AND name=? AND fingerprint=?",
            {orderId, name, hash})[0];
        audit(db, user, "attach", "patient_order", orderId);
        return created[0];
    }

    if (method == "GET" && !orderId) {
        int before = 0;
        if (request.has_param("before")) {
            const auto cursor = request.get_param_value("before");
            check(std::regex_match(cursor, std::regex("[1-9][0-9]{0,9}")), "Некоректний курсор");
            before = std::stoi(cursor);
        }
        J args = {patientId};
        std::string filter;
        if (before) {
            filter = " AND o.id<?";
            args.push_back(before);
        }
        auto orders = db.query(
            "SELECT o.id,o.title,o.instructions,o.due_date::text,o.status,o.created,o.updated,u.name author "
            "FROM patient_orders o JOIN users u ON u.id=o.author_id "
            "WHERE o.patient_id=?" + filter + " ORDER BY o.id DESC LIMIT 50", args);
        for (auto& order : orders) {
            order["attachments"] = documents ? db.query(
                "SELECT id,name,media_type FROM patient_order_attachments WHERE order_id=? ORDER BY id", {order["id"]})
                : J::array();
        }
        return {{"items", orders}, {"can_attach", documents}};
    }

    if (method == "PATCH" && orderId) {
        const auto status = str(body, "status", 10);
        check(status == "completed" || status == "cancelled", "Оберіть результат призначення");
        const auto rows = db.query("SELECT status FROM patient_orders WHERE id=? AND patient_id=? FOR UPDATE",
                                   {orderId, patientId});
        check(!rows.empty(), "Призначення не знайдено", 404);
        if (rows[0]["status"] == status) return {{"id", orderId}};
        check(rows[0]["status"] == "planned", "Призначення вже закрито", 409);
        db.query("UPDATE patient_orders SET status=?,updated=? WHERE id=?", {status, now(), orderId});
        audit(db, user, status, "patient_order", orderId);
        return {{"id", orderId}};
    }

    check(method == "POST" && !orderId, "Метод не дозволений", 405);
    const auto key = str(body, "client_key", 80);
    check(std::regex_match(key, std::regex("[A-Za-z0-9-]{16,80}")), "Некоректний ключ призначення");
    db.query("SELECT pg_advisory_xact_lock(hashtextextended(?,0))",
             {"patient-order:" + std::to_string(user["id"].get<int>()) + ":" + std::to_string(patientId) + ":" + key});
    const auto fingerprint = digest(body.dump());
    auto prior = db.query("SELECT id,fingerprint FROM patient_orders WHERE patient_id=? AND author_id=? AND client_key=?",
                          {patientId, user["id"], key});
    if (!prior.empty()) {
        check(prior[0]["fingerprint"] == fingerprint, "Призначення вже збережено з іншими даними", 409);
        return {{"id", prior[0]["id"]}};
    }
    const auto title = str(body, "title", 250), instructions = str(body, "instructions", 16000);
    const auto due = str(body, "due_date", 10, false);
    if (!due.empty()) validDate(due);
    const auto stamp = now();
    auto row = db.query("INSERT INTO patient_orders(patient_id,author_id,title,instructions,due_date,client_key,fingerprint,created,updated) "
                        "VALUES(?,?,?,?,?::date,?,?,?,?) RETURNING id",
                        {patientId, user["id"], title, instructions, due.empty() ? J(nullptr) : J(due), key, fingerprint, stamp, stamp})[0];
    audit(db, user, "create", "patient_order", row["id"].get<int>());
    return row;
}
