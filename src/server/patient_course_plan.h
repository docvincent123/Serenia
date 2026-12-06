#pragma once

J patientCoursePlan(DB& db, const J& user, const std::string& method, int patientId, int courseId) {
    allow(user, {"admin","psychologist"});
    check(method=="GET", "Метод не дозволений",405);
    getPatient(db,user,patientId);
    const auto access = centerAccess(db);
    check(centerModuleEnabled(db,"rehabilitation",access), "Модуль реабілітації вимкнено",403);
    if (user["role"]!="admin")
        check(db.query("SELECT 1 FROM user_module_blocks WHERE user_id=? AND module='clinical'",{user["id"]}).empty(),
              "Доступ до клінічного плану обмежено адміністратором",403);

    const auto rows = db.query(
        "SELECT c.id,c.course_no,c.status,c.started_at,c.ended_at,u.name psychologist FROM patient_courses c "
        "JOIN users u ON u.id=c.psychologist_id WHERE c.patient_id=? AND c.id=?", {patientId,courseId});
    check(!rows.empty(),"Курс не знайдено",404);
    J plan = rows[0];
    const auto today = now().substr(0,10);
    auto goalSummary = db.query(
        "SELECT count(*) total,count(*) FILTER(WHERE state='achieved') achieved,"
        "count(*) FILTER(WHERE state='planned') planned,count(*) FILTER(WHERE state='in_progress') in_progress,"
        "count(*) FILTER(WHERE state='paused') paused,"
        "count(*) FILTER(WHERE state IN ('planned','in_progress') AND NULLIF(target_date,'')<?) overdue "
        "FROM rehabilitation_goals WHERE patient_id=? AND course_id=?", {today,patientId,courseId});
    plan["goals"] = goalSummary[0];
    plan["orders"] = db.query(
        "SELECT count(*) total,count(*) FILTER(WHERE status='completed') completed,"
        "count(*) FILTER(WHERE status='planned') planned,count(*) FILTER(WHERE status='in_progress') in_progress,"
        "count(*) FILTER(WHERE status='cancelled') cancelled,"
        "count(*) FILTER(WHERE status IN ('planned','in_progress') AND due_date<?::date) overdue,"
        "min(due_date) FILTER(WHERE status IN ('planned','in_progress') AND due_date>=?::date)::text next_due "
        "FROM patient_orders WHERE patient_id=? AND course_id=?", {today,today,patientId,courseId})[0];
    int psychologist = user["role"]=="psychologist" ? user["id"].get<int>() : 0;
    plan["consultations"] = db.query(
        "SELECT count(*) total, max(a.start) last_at FROM consultations c JOIN appointments a ON a.id=c.appointment_id "
        "WHERE c.patient_id=? AND (?=0 OR c.psychologist_id=?) AND left(a.start,10)>=? "
        "AND (coalesce(?, '')='' OR left(a.start,10)<=?)",
        {patientId,psychologist,psychologist,plan["started_at"],plan["ended_at"],plan["ended_at"]})[0];
    if (plan["status"]=="active" && (user["role"]=="admin" ||
        db.query("SELECT 1 FROM user_module_blocks WHERE user_id=? AND module='appointments'",{user["id"]}).empty())) {
        const auto next = db.query(
            "SELECT a.start,u.name psychologist FROM appointments a JOIN attendees t ON t.appointment_id=a.id "
            "JOIN users u ON u.id=a.psychologist_id WHERE t.patient_id=? AND (?=0 OR a.psychologist_id=?) "
            "AND a.start>=? AND left(a.start,10)>=? AND a.status IN ('scheduled','confirmed') "
            "AND t.visit_status='' ORDER BY a.start,a.id LIMIT 1",
            {patientId,psychologist,psychologist,now().substr(0,16),plan["started_at"]});
        if (!next.empty()) plan["next_visit"] = next[0];
    }
    return plan;
}
