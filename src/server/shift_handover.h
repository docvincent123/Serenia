#pragma once
// Operational handover: deliberately excludes patient records and private
// consultation content. Reception and administrators manage tasks. The medical
// director sees the outstanding tasks from previous shifts.
J shiftHandover(DB&db,const J&u,const httplib::Request&r,const J&body){
    const auto &path=r.path;
    const bool overdue=path=="/api/operations/handover-overdue";
    if(overdue){
        allow(u,{"director"});
        check(r.method=="GET","Доступ лише до перегляду передачі зміни",405);
    }else allow(u,{"admin","reception"});
    if(overdue||path=="/api/operations/handover"){
        if(r.method=="GET"){
            const std::string where=overdue ?
                "WHERE h.state IN ('open','accepted') AND h.shift_date<COALESCE((SELECT max(shift_date) FROM shift_days WHERE closed_at IS NULL),?) " : "";
            return db.query("SELECT h.id,h.shift_date,h.summary,h.priority,h.state,h.created_at,"
                "u.name created_by,coalesce(a.name,'') accepted_by,h.accepted_by accepted_by_id,h.accepted_at,coalesce(c.name,'') resolved_by,h.resolved_at "
                "FROM shift_handover h JOIN users u ON u.id=h.created_by "
                "LEFT JOIN users a ON a.id=h.accepted_by LEFT JOIN users c ON c.id=h.resolved_by "+where+
                "ORDER BY (CASE WHEN h.state='resolved' THEN 1 ELSE 0 END),h.id DESC LIMIT 100",
                overdue?J::array({now().substr(0,10)}):J::array());
        }
        check(r.method=="POST","Метод не дозволений",405);
        const auto summary=str(body,"summary",300);
        const auto priority=str(body,"priority",12);
        const auto key=str(body,"client_key",80);
        check(priority=="normal"||priority=="important"||priority=="urgent","Невірний пріоритет",400);
        check(!summary.empty()&&summary.find_first_not_of(" \t\n\r")!=std::string::npos,"Введіть завдання передачі зміни",400);
        auto previous=db.query("SELECT id,summary,priority FROM shift_handover WHERE created_by=? AND client_key=?",{u["id"],key});
        if(!previous.empty()){
            check(previous[0]["summary"]==summary&&previous[0]["priority"]==priority,"Ключ запису вже використано для іншого завдання",409);
            return {{"id",previous[0]["id"]},{"replayed",true}};
        }
        const auto shift=db.query("SELECT shift_date FROM shift_days WHERE closed_at IS NULL ORDER BY opened_at DESC LIMIT 1");
        check(!shift.empty(),"Зміна не відкрита",423);
        const auto inserted=db.query("INSERT INTO shift_handover(shift_date,summary,priority,created_by,client_key,created_at) "
            "VALUES(?,?,?,?,?,?) ON CONFLICT(created_by,client_key) DO NOTHING RETURNING id",{shift[0]["shift_date"],summary,priority,u["id"],key,now()});
        if(inserted.empty()){
            // Another API process committed this receipt between SELECT and INSERT.
            const auto concurrent=db.query("SELECT id,summary,priority FROM shift_handover WHERE created_by=? AND client_key=?",{u["id"],key});
            check(!concurrent.empty(),"Завдання вже передано; оновіть перелік",409);
            check(concurrent[0]["summary"]==summary&&concurrent[0]["priority"]==priority,"Ключ запису вже використано для іншого завдання",409);
            return {{"id",concurrent[0]["id"]},{"replayed",true}};
        }
        const int id=inserted[0]["id"].get<int>();
        audit(db,u,"create","shift_handover",id);
        return {{"id",id},{"replayed",false}};
    }
    check(std::regex_match(path,std::regex("/api/operations/handover/[0-9]+")),"Невідомий запис",404);
    check(r.method=="PATCH","Метод не дозволений",405);
    const auto state=str(body,"state",16);
    check(state=="accepted"||state=="resolved","Некоректний статус завдання",400);
    const int id=std::stoi(path.substr(std::string("/api/operations/handover/").size()));
    const auto current=db.query("SELECT state,accepted_by FROM shift_handover WHERE id=? FOR UPDATE",{id});
    check(!current.empty(),"Завдання не знайдено",404);
    const auto &task=current[0];
    if(state=="accepted"&&task["state"]==state&&task["accepted_by"]==u["id"])
        return {{"id",id},{"state",state}};
    if(state=="accepted"){
        check(task["state"]=="open","Завдання вже прийнято або завершено іншим працівником",409);
        db.query("UPDATE shift_handover SET state='accepted',accepted_by=?,accepted_at=? WHERE id=?",{u["id"],now(),id});
    }else{
        check(task["state"]!="resolved","Завдання вже завершено",409);
        check(task["state"]=="open"||task["accepted_by"]==u["id"]||u["role"]=="admin",
              "Завершити завдання може відповідальний або адміністратор",403);
        db.query("UPDATE shift_handover SET state='resolved',resolved_by=?,resolved_at=? WHERE id=?",{u["id"],now(),id});
    }
    audit(db,u,state=="accepted"?"accept":"resolve","shift_handover",id);
    return {{"id",id},{"state",state}};
}
