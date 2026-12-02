#pragma once

J activeReportShift(DB &db) {
    const auto rows=db.query("SELECT shift_date,report_round FROM shift_days WHERE closed_at IS NULL "
                             "ORDER BY opened_at DESC LIMIT 1 FOR UPDATE");
    return rows.empty()?J::object():rows[0];
}

void enrollShiftStaff(DB &db, const J &shift, const J &user, const std::string &source="") {
    if(shift.empty())return;
    db.query("INSERT INTO shift_completion_reports(shift_date,report_round,user_id,role,source) VALUES(?,?,?,?,?) "
             "ON CONFLICT(shift_date,report_round,user_id) DO UPDATE SET source=EXCLUDED.source "
             "WHERE EXCLUDED.source<>'' AND shift_completion_reports.source<>EXCLUDED.source",
             {shift["shift_date"],shift["report_round"],user["id"],user["role"],source});
}

J pendingShiftReports(DB &db, const J &shift) {
    return db.query("SELECT u.name,r.role FROM shift_completion_reports r JOIN users u ON u.id=r.user_id "
                    "WHERE r.shift_date=? AND r.report_round=? AND r.submitted_at IS NULL AND u.active "
                    "ORDER BY u.name",{shift["shift_date"],shift["report_round"]});
}

J personalShiftReport(DB &db, const J &shift, const J &user) {
    const auto found=db.query("SELECT summary,incidents,handover,submitted_at FROM shift_completion_reports "
                             "WHERE shift_date=? AND report_round=? AND user_id=?",
                             {shift["shift_date"],shift["report_round"],user["id"]});
    return found.empty()?J::object():found[0];
}

void submitShiftReport(DB &db, const J &shift, const J &user, const J &body) {
    const auto summary=str(body,"summary",10000);
    check(summary.find_first_not_of(" \t\r\n")!=std::string::npos,"Заповніть підсумок роботи",422);
    enrollShiftStaff(db,shift,user);
    db.query("UPDATE shift_completion_reports SET summary=?,incidents=?,handover=?,submitted_at=? "
             "WHERE shift_date=? AND report_round=? AND user_id=?",
             {summary,str(body,"incidents",10000,false),str(body,"handover",10000,false),now(),
              shift["shift_date"],shift["report_round"],user["id"]});
    audit(db,user,"submit","staff_shift_report",user["id"].get<int>());
}

J shiftCompletion(DB &db, const J &user, const httplib::Request &request, const J &body) {
    if(request.path=="/api/shift-completion/history"){
        check(request.method=="GET","Метод не дозволений",405);
        const auto from=request.has_param("from")?request.get_param_value("from"):now().substr(0,8)+"01";
        const auto to=request.has_param("to")?request.get_param_value("to"):now().substr(0,10);
        validDate(from); validDate(to);
        check(from<=to,"Перевірте період звітів",422);
        const bool own=user["role"]!="admin"&&user["role"]!="director";
        J parameters={from,to};
        if(own)parameters.push_back(user["id"]);
        auto reports=db.query(std::string("SELECT r.*,u.name FROM shift_completion_reports r JOIN users u ON u.id=r.user_id "
                       "WHERE r.submitted_at IS NOT NULL AND r.shift_date BETWEEN ? AND ?")+
                       (own?" AND r.user_id=?":"")+" ORDER BY r.shift_date DESC,r.report_round DESC,u.name",parameters);
        const auto personal=db.query(std::string("SELECT substr(s.starts_at,1,10) shift_date,1 report_round,s.user_id,s.role,\'Desktop\' source,s.summary,s.incidents,s.handover,s.completed_at submitted_at,u.name,s.starts_at,s.ends_at FROM staff_personal_shifts s JOIN users u ON u.id=s.user_id WHERE s.completed_at IS NOT NULL AND substr(s.starts_at,1,10) BETWEEN ? AND ?")+(own?" AND s.user_id=?":"")+" ORDER BY s.starts_at DESC",parameters);
        for(const auto &entry:personal)reports.push_back(entry);
        std::stable_sort(reports.begin(),reports.end(),[](const J &a,const J &b){return a.value("submitted_at",std::string())>b.value("submitted_at",std::string());});
        return reports;
    }
    const auto shift=activeReportShift(db);
    if(request.method=="POST"){
        check(!shift.empty(),"Немає відкритої зміни",409);
        check(str(body,"shift_date",10)==shift["shift_date"].get<std::string>() && num(body,"report_round")==shift["report_round"].get<int>(),
              "Зміна оновилася. Відкрийте звіт за поточну зміну.",409);
        submitShiftReport(db,shift,user,body);
    }else check(request.method=="GET","Метод не дозволений",405);
    if(shift.empty())return {{"open",false}};
    enrollShiftStaff(db,shift,user);
    J result=shift;
    result["open"]=true;
    result["own"]=personalShiftReport(db,shift,user);
    if(user["role"]=="admin")result["pending"]=pendingShiftReports(db,shift);
    return result;
}


J personalDutyStatus(DB &db,const J &user) {
    const auto current=now();
    auto rows=db.query("SELECT id,starts_at,ends_at FROM staff_personal_shifts WHERE user_id=? "
        "AND cancelled_at IS NULL AND completed_at IS NULL AND starts_at<=? ORDER BY starts_at,id LIMIT 1",
        {user["id"],current});
    if(rows.empty()){
        auto upcoming=db.query("SELECT id,starts_at,ends_at FROM staff_personal_shifts WHERE user_id=? "
            "AND cancelled_at IS NULL AND completed_at IS NULL AND starts_at>? ORDER BY starts_at,id LIMIT 1",{user["id"],current});
        return {{"open",false},{"due",false},{"upcoming",upcoming.empty()?J::object():upcoming[0]},{"server_now",current}};
    }
    J result=rows[0];result["open"]=true;result["due"]=result["ends_at"].get<std::string>()<=current;
    result["server_now"]=current;return result;
}
J personalDuty(DB &db,const J &user,const httplib::Request &r,const J &body,const std::string &token) {
    if(r.method=="GET")return personalDutyStatus(db,user);
    check(r.method=="POST","Метод не дозволений",405);
    const auto id=num(body,"id");
    const auto summary=str(body,"summary",10000);
    check(summary.find_first_not_of(" \t\r\n")!=std::string::npos,"Заповніть підсумок роботи",422);
    db.query("SELECT id FROM users WHERE id=? FOR UPDATE",{user["id"]});
    const auto row=db.query("SELECT id,starts_at,ends_at,completed_at FROM staff_personal_shifts "
        "WHERE id=? AND user_id=? AND cancelled_at IS NULL FOR UPDATE",{id,user["id"]});
    check(!row.empty(),"Вашу зміну не знайдено",404);
    check(row[0]["completed_at"].is_null(),"Звіт уже подано",409);
    check(row[0]["starts_at"].get<std::string>()<=now(),"Зміна ще не почалася",409);
    // Save the report atomically with completion. Other staff and the center remain available.
    const auto finished=now();
    db.query("UPDATE staff_personal_shifts SET completed_at=?,role=?,summary=?,incidents=?,handover=? WHERE id=?",
        {finished,user["role"],summary,str(body,"incidents",10000,false),str(body,"handover",10000,false),id});
    audit(db,user,"complete","personal_shift",id);
    db.query("DELETE FROM sessions WHERE token=? AND user_id=?",{token,user["id"]});
    return {{"id",id},{"completed",true},{"completed_at",finished},{"open",false}};
}
J personalDutySchedule(DB &db,const J &user,const httplib::Request &r,const J &body) {
    allow(user,{"admin"});
    if(r.method=="GET")return db.query("SELECT s.id,s.user_id,u.name,s.starts_at,s.ends_at,s.completed_at,s.cancelled_at,"
        "CASE WHEN s.completed_at IS NOT NULL THEN 'completed' WHEN s.starts_at>? THEN 'planned' WHEN s.ends_at<=? THEN 'due' ELSE 'active' END status "
        "FROM staff_personal_shifts s JOIN users u ON u.id=s.user_id WHERE s.cancelled_at IS NULL ORDER BY s.starts_at DESC,s.id DESC LIMIT 1000",{now(),now()});
    if(r.method=="DELETE"){
        int id=num(body,"id");
        const auto row=db.query("SELECT user_id FROM staff_personal_shifts WHERE id=?",{id});
        check(!row.empty(),"Зміну не знайдено",404);
        db.query("SELECT id FROM users WHERE id=? FOR UPDATE",{row[0]["user_id"]});
        auto changed=db.query("UPDATE staff_personal_shifts SET cancelled_at=? WHERE id=? AND cancelled_at IS NULL AND completed_at IS NULL AND starts_at>? RETURNING id",{now(),id,now()});
        check(!changed.empty(),"Скасувати можна лише майбутню зміну",409);
        audit(db,user,"cancel","personal_shift",id);return {{"id",id}};
    }
    check(r.method=="POST","Метод не дозволений",405);
    const int staff=num(body,"user_id");
    const auto start=str(body,"starts_at",16),end=str(body,"ends_at",16);
    validTime(start);validTime(end);check(start<end,"Кінець зміни має бути пізніше початку",422);
    check(!db.query("SELECT id FROM users WHERE id=? AND active=TRUE FOR UPDATE",{staff}).empty(),"Оберіть активного працівника",404);
    check(db.query("SELECT id FROM staff_personal_shifts WHERE user_id=? AND cancelled_at IS NULL AND starts_at<? AND ends_at>? LIMIT 1",{staff,end,start}).empty(),"Цей працівник уже має зміну в обраному проміжку",409);
    const int id=db.query("INSERT INTO staff_personal_shifts(user_id,starts_at,ends_at,created_by,created_at) VALUES(?,?,?,?,?) RETURNING id",{staff,start,end,user["id"],now()})[0]["id"].get<int>();
    audit(db,user,"create","personal_shift",id);
    return {{"id",id}};
}
