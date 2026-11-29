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
        return db.query(std::string("SELECT r.*,u.name FROM shift_completion_reports r JOIN users u ON u.id=r.user_id "
                       "WHERE r.submitted_at IS NOT NULL AND r.shift_date BETWEEN ? AND ?")+
                       (own?" AND r.user_id=?":"")+" ORDER BY r.shift_date DESC,r.report_round DESC,u.name",parameters);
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
