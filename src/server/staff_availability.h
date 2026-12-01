#pragma once

J staffAvailabilityOn(DB& db, int userId, const std::string& day) {
    auto rows = db.query(
        "SELECT kind,time_from,time_to FROM staff_availability "
        "WHERE user_id=? AND cancelled_at='' AND ?::date BETWEEN date_from AND date_to",
        {userId, day});
    return rows.empty() ? J::object() : rows[0];
}

void checkStaffBooking(DB& db, int userId, const std::string& start, const std::string& end) {
    // Serialize booking, roster assignment and availability edits for this employee.
    db.query("SELECT id FROM users WHERE id=? FOR UPDATE", {userId});
    const auto availability = staffAvailabilityOn(db, userId, start.substr(0, 10));
    const auto kind = availability.value("kind", "");
    check(kind != "leave", "Працівник у відпустці", 409);
    if (kind == "work")
        check(start.substr(11) >= availability["time_from"].get<std::string>() &&
              end.substr(11) <= availability["time_to"].get<std::string>(),
              "Запис поза індивідуальним графіком працівника", 409);
}

J staffAvailability(DB& db, const J& user, const httplib::Request& request, const J& body) {
    allow(user, {"admin"});
    if (request.method == "GET") {
        const auto from = request.has_param("from") ? request.get_param_value("from") : now().substr(0, 10);
        validDate(from);
        return db.query(
            "SELECT a.id,a.user_id,u.name,a.kind,a.date_from::text,a.date_to::text,a.time_from,a.time_to "
            "FROM staff_availability a JOIN users u ON u.id=a.user_id "
            "WHERE a.cancelled_at='' AND a.date_to>=?::date ORDER BY a.date_from,a.id LIMIT 1000", {from});
    }
    if (request.method == "DELETE") {
        const auto id = num(body, "id");
        auto rows = db.query("SELECT user_id FROM staff_availability WHERE id=?", {id});
        check(!rows.empty(), "Запис графіка не знайдено", 404);
        db.query("SELECT id FROM users WHERE id=? FOR UPDATE", {rows[0]["user_id"]});
        auto changed = db.query("UPDATE staff_availability SET cancelled_at=? WHERE id=? AND cancelled_at='' RETURNING id",
                                {now(), id});
        if (!changed.empty()) audit(db, user, "cancel", "staff_availability", id);
        return {{"id", id}};
    }
    check(request.method == "POST", "Метод не дозволений", 405);
    const auto staffId = num(body, "user_id");
    const auto kind = str(body, "kind", 5);
    const auto from = str(body, "date_from", 10), to = str(body, "date_to", 10);
    validDate(from);
    validDate(to);
    check(kind == "work" || kind == "leave", "Виберіть роботу або відпустку");
    check(from <= to && from >= now().substr(0, 10), "Вкажіть чинний або майбутній період");
    auto starts = str(body, "time_from", 5, false), ends = str(body, "time_to", 5, false);
    if (kind == "work") {
        validTime(from + "T" + starts);
        validTime(from + "T" + ends);
        check(starts < ends, "Кінець зміни має бути пізніше початку");
    } else {
        starts.clear();
        ends.clear();
    }
    check(!db.query("SELECT id FROM users WHERE id=? AND active=TRUE FOR UPDATE", {staffId}).empty(),
          "Оберіть активного працівника", 404);
    check(db.query("SELECT id FROM staff_availability WHERE user_id=? AND cancelled_at='' "
                   "AND date_from<=?::date AND date_to>=?::date", {staffId, to, from}).empty(),
          "У цьому періоді вже є запис графіка. Скасуйте його перед зміною.", 409);
    check(db.query("SELECT id FROM appointments WHERE psychologist_id=? "
                   "AND start>=? AND start<? AND status IN ('draft','scheduled','confirmed') "
                   "AND (?='leave' OR substr(start,12)<? OR substr(\"end\",12)>?) LIMIT 1",
                   {staffId, from + "T00:00", to + "T24:00", kind, starts, ends}).empty(),
          "Перенесіть прийоми, які виходять за межі нового графіка", 409);
    if (kind == "leave")
        check(db.query("SELECT 1 FROM psychologist_shift_roster r JOIN shift_days s USING(shift_date) "
                       "WHERE r.psychologist_id=? AND r.removed_at='' AND s.closed_at IS NULL "
                       "AND r.shift_date BETWEEN ? AND ? LIMIT 1", {staffId, from, to}).empty(),
              "Спочатку зніміть спеціаліста з відкритої зміни", 409);
    auto id = db.query("INSERT INTO staff_availability(user_id,kind,date_from,date_to,time_from,time_to) "
                       "VALUES(?,?,?::date,?::date,?,?) RETURNING id",
                       {staffId, kind, from, to, starts, ends})[0]["id"].get<int>();
    audit(db, user, "create", "staff_availability", id);
    return {{"id", id}};
}
