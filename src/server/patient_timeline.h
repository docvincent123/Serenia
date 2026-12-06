#pragma once

J patientTimeline(DB& db, const J& user, const httplib::Request& request, int patientId) {
    getPatient(db, user, patientId);
    const auto filter = request.has_param("filter") ? request.get_param_value("filter") : "all";
    check(filter == "all" || filter == "visits" || filter == "documents" || filter == "care",
          "Оберіть категорію історії");
    int page = 1;
    if (request.has_param("page")) {
        const auto value = request.get_param_value("page");
        check(std::regex_match(value, std::regex("[1-9][0-9]{0,4}")), "Некоректна сторінка історії");
        page = std::stoi(value);
    }

    const auto access = centerAccess(db);
    const bool clinician = user["role"] == "psychologist";
    const bool reception = user["role"] == "reception";
    const auto denied = user["role"] == "admin" ? J::array() :
        db.query("SELECT module FROM user_module_blocks WHERE user_id=?", {user["id"]});
    const auto canRead = [&](const std::string& module) {
        return centerModuleEnabled(db, module, access) && std::none_of(denied.begin(), denied.end(),
            [&](const J& row) { return row["module"] == module; });
    };
    const bool visits = canRead("appointments");
    const bool documents = canRead("documents");
    const bool rehabilitation = canRead("rehabilitation");
    const bool clinical = !reception && canRead("clinical");
    J filters = {"all"};
    if (visits) filters.push_back("visits");
    if (documents) filters.push_back("documents");
    filters.push_back("care"); // Every chart includes its course history.
    check(std::find(filters.begin(), filters.end(), filter) != filters.end(), "Категорія історії недоступна", 403);

    std::vector<std::string> sources;
    if (filter == "all")
        sources.push_back("SELECT p.created,'registration',p.id,'','','' "
                          "FROM patients p, context x WHERE p.id=x.patient");
    if (filter == "all" || filter == "care") {
        sources.push_back("SELECT c.started_at,'course_opened',c.id,'','Курс № '||c.course_no,u.name "
                          "FROM patient_courses c JOIN users u ON u.id=c.psychologist_id, context x WHERE c.patient_id=x.patient");
        sources.push_back("SELECT c.ended_at,'course_closed',c.id,c.status,'Курс № '||c.course_no,'' "
                          "FROM patient_courses c, context x WHERE c.patient_id=x.patient AND COALESCE(c.ended_at,'')<>''");
        if (rehabilitation) sources.push_back(
            "SELECT r.created,'referral',r.id,r.status,r.destination_type,r.destination_name "
            "FROM patient_referrals r, context x WHERE r.patient_id=x.patient");
        if (!reception && rehabilitation) sources.push_back(
            "SELECT h.created,'rehab',h.id,h.state,g.title,'' FROM rehabilitation_goal_updates h "
            "JOIN rehabilitation_goals g ON g.id=h.goal_id, context x WHERE g.patient_id=x.patient");
        if (clinical) {
            sources.push_back(std::string(
                "SELECT c.created,'consultation',c.id,'',u.name,'' FROM consultations c "
                "JOIN users u ON u.id=c.psychologist_id, context x WHERE c.patient_id=x.patient") +
                (clinician ? " AND c.psychologist_id=x.actor" : ""));
            sources.push_back("SELECT o.created,'order',o.id,o.status,o.title,'' "
                              "FROM patient_orders o, context x WHERE o.patient_id=x.patient");
        }
    }
    if (visits && (filter == "all" || filter == "visits")) sources.push_back(std::string(
        "SELECT a.start,'visit',a.id,COALESCE(NULLIF(t.visit_status,''),a.status),u.name,r.name "
        "FROM attendees t JOIN appointments a ON a.id=t.appointment_id "
        "JOIN users u ON u.id=a.psychologist_id JOIN rooms r ON r.id=a.room_id, context x "
        "WHERE t.patient_id=x.patient AND a.start<=x.stamp AND a.status<>'draft'") +
        (clinician ? " AND a.psychologist_id=x.actor" : ""));
    if (documents && (filter == "all" || filter == "documents")) sources.push_back(
        "SELECT COALESCE(NULLIF(d.signed_at,''),d.created),'document',d.id,d.status,d.title,'' "
        "FROM patient_documents d, context x WHERE d.patient_id=x.patient" + registrationDocumentFilter(user));

    std::string sql = "WITH context AS (SELECT ?::bigint patient, ?::text stamp, ?::bigint actor), "
                      "events(at,kind,id,status,title,detail) AS (";
    for (size_t index = 0; index < sources.size(); ++index) {
        if (index) sql += " UNION ALL ";
        sql += sources[index];
    }
    constexpr int pageSize = 20;
    auto items = db.query(sql + ") SELECT at,kind,id,status,title,detail FROM events "
                                "WHERE at<>'' ORDER BY at DESC,kind,id DESC LIMIT ? OFFSET ?",
                         {patientId, now().substr(0, 16), user["id"], pageSize + 1, (page - 1) * pageSize});
    const bool more = items.size() > pageSize;
    if (more) items.erase(items.end() - 1);
    return {{"items", items}, {"filters", filters}, {"page", page}, {"has_more", more}};
}
