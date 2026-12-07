#pragma once

// Administrative document types visible to reception staff.
std::string registrationDocumentFilter(const J &user) {
    return user["role"]=="reception" ?
        " AND d.document_type IN ('informed_consent','data_processing','center_rules','family_consent','service_refusal')" : "";
}

J patientCourseList(DB &db, const J &user, int patientId) {
    const bool reception=user["role"]=="reception";
    return db.query(std::string("SELECT ")+(reception?"c.id,c.course_no,c.psychologist_id,c.started_at,c.ended_at,c.status":"c.*")+
    ",ps.name psychologist,cb.name created_by_name FROM patient_courses c JOIN users ps ON ps.id=c.psychologist_id "
    "LEFT JOIN users cb ON cb.id=c.created_by WHERE c.patient_id=? ORDER BY c.course_no DESC",{patientId});
}

J patientReferralList(DB &db, const J &user, int id) {
    const auto fields=user["role"]=="reception"?
        "r.id,r.patient_id,r.destination_type,r.destination_name,r.status,r.created":"r.*";
    return db.query(std::string("SELECT ")+fields+",us.name created_by_name FROM patient_referrals r "
                    "JOIN users us ON us.id=r.created_by WHERE r.patient_id=? ORDER BY r.id DESC",{id});
}

int savePatientReferral(DB& db,const J& author,int patient,const J& fields,
                        const J& consultation=nullptr,const J* actor=nullptr) {
    const auto status=fields.contains("status")?str(fields,"status",20):"recommended";
    check(status=="recommended"||status=="sent"||status=="completed"||status=="cancelled",
          "Некоректний статус направлення");
    db.query("INSERT INTO patient_referrals(patient_id,destination_type,destination_name,reason,status,"
             "created_by,created,consultation_id) VALUES(?,?,?,?,?,?,?,?)",
             {patient,str(fields,"destination_type",100),str(fields,"destination_name",200,false),
              str(fields,"reason",3000,false),status,author["id"],now(),consultation});
    const int id=db.id();
    audit(db,actor?*actor:author,"create","referral",id);
    return id;
}

J savePatientDocument(DB&db,const J&u,int pid,const J&b){
 auto patient=getPatient(db,u,pid);
 const int consentVersion=b.value("consent_version",0);
 if(consentVersion>0){
  const auto policy=currentConsentPolicy(db);
  bool matched=false;for(const auto&rule:policy["templates"])
   if(rule["document_type"]==b.value("document_type",std::string())&&rule["version"]==consentVersion&&rule["content"]==b.value("content",std::string()))matched=true;
  check(matched,"Згода має відповідати затвердженій версії центру",409);
 }
auto type=str(b,"document_type",40),title=str(b,"title",200),content=str(b,"content",30000,false),status=str(b,"status",20),signedName=str(b,"signed_by_name",200,false),signature=str(b,"signature_data",2000000,false);check(type=="informed_consent"||type=="data_processing"||type=="center_rules"||type=="family_consent"||type=="service_refusal"||type=="other","Некоректний тип документа");check(status=="signed"||status=="refused","Некоректний статус документа");auto source=str(b,"source",20,false);if(source.empty())source="digital";
check(u["role"]!="reception"||type!="other","Реєстратура оформлює згоди, правила і відмови",403);
check(source=="digital"||source=="paper_scan","Некоректне джерело документа");
auto scan=str(b,"scan_data",6000000,false),original=str(b,"original_data",6000000,false);
check(!b.contains("paper_signed")||b["paper_signed"].is_boolean(),"Перевірте підтвердження підпису");
bool paperSigned=b.value("paper_signed",false);
if(source=="paper_scan"){
 imageData(scan);imageData(original);
 check(signature.empty(),"Паперовий документ не потребує цифрового підпису");
 if(status=="signed")check(paperSigned&&!signedName.empty(),"Перевірте підпис на папері та вкажіть ПІБ підписанта");
}else{
 check(scan.empty()&&original.empty()&&!paperSigned,"Вкладення доступні для паперового документа");
 if(status=="signed"){check(!signedName.empty(),"Вкажіть ПІБ підписанта");imageData(signature);}
}auto centerRows=db.query("SELECT center_name,address,phone,email FROM center_settings WHERE id=1");auto center=centerRows.empty()?J::object():centerRows[0];auto signedAt=now();db.query("INSERT INTO patient_documents(patient_id,document_type,title,content,status,signed_by_name,signature_data,signed_at,patient_name,patient_no_snapshot,patient_dob,patient_category,center_name_snapshot,center_address_snapshot,center_phone_snapshot,center_email_snapshot,created_by,created) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)",{pid,type,title,content,status,signedName,signature,signedAt,patient["name"],patient["patient_no"],patient["dob"],patient["category"],center.value("center_name",std::string("Lemvori Care")),center.value("address",std::string{}),center.value("phone",std::string{}),center.value("email",std::string{}),u["id"],signedAt});int id=db.id();db.query("UPDATE patient_documents SET source=?,scan_data=?,original_data=?,paper_signed=? WHERE id=?",{source,scan,original,paperSigned,id});db.query("UPDATE patient_documents SET consent_version=?,registration_reference=?,patient_identity_hash=? WHERE id=?",{b.value("consent_version",0),str(b,"registration_reference",80,false),digest(patient["name"].get<std::string>()+"\n"+patient["dob"].get<std::string>()),id});audit(db,u,"create","patient_document",id);return {{"id",id},{"signed_at",signedAt},{"patient_name",patient["name"]},{"patient_no_snapshot",patient["patient_no"]}};
}
