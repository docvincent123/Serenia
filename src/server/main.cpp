#ifdef _WIN32
#ifndef NOMINMAX
#define NOMINMAX
#endif
#endif
#include <httplib.h>
#include <nlohmann/json.hpp>
#include <libpq-fe.h>
#include <openssl/evp.h>
#include <openssl/rand.h>
#include <openssl/crypto.h>
#include <openssl/pem.h>
#include <openssl/x509v3.h>
#include <algorithm>
#include <chrono>
#include <ctime>
#include <filesystem>
#include <iomanip>
#include <iostream>
#include <map>
#include <memory>
#include <mutex>
#include <regex>
#include <sstream>
#include <stdexcept>
#include <string_view>
#include <vector>
#include <cstdlib>
#include <limits>
#include <fstream>
#include "schema.h"
using J=nlohmann::json;
#include "host_resources.h"
// Windows environment strings are UTF-16; getenv converts them through the
// current ANSI code page, corrupting Ukrainian names and passwords.
std::string environmentUtf8(const char* key) {
#ifdef _WIN32
    std::wstring wideKey(key, key + std::char_traits<char>::length(key));
    const wchar_t* value = _wgetenv(wideKey.c_str());
    if (!value || !*value) return {};
    int length = static_cast<int>(wcslen(value));
    int bytes = WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, value, length, nullptr, 0, nullptr, nullptr);
    if (!bytes) throw std::runtime_error("Invalid Unicode environment value");
    std::string result(bytes, '\0');
    WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, value, length, result.data(), bytes, nullptr, nullptr);
    return result;
#else
    const char* value = std::getenv(key);
    return value ? value : "";
#endif
}
struct Error:std::runtime_error {int status; Error(int s,const std::string&m):runtime_error(m),status(s){}};
void check(bool yes,const std::string&m,int status=400){if(!yes)throw Error(status,m);}
long long epoch(){return std::chrono::duration_cast<std::chrono::seconds>(std::chrono::system_clock::now().time_since_epoch()).count();}
std::string now(){auto t=std::time(nullptr);std::tm tm{};
#ifdef _WIN32
localtime_s(&tm,&t);
#else
localtime_r(&t,&tm);
#endif
char buf[32]{}; std::strftime(buf,sizeof(buf),"%Y-%m-%dT%H:%M:%S",&tm);return buf;}
std::string hex(const unsigned char*p,size_t n){const char*digits="0123456789abcdef";std::string s;for(size_t i=0;i<n;++i){s+=digits[p[i]>>4];s+=digits[p[i]&15];}return s;}
std::string randomToken(){unsigned char b[32];if(RAND_bytes(b,sizeof b)!=1)throw std::runtime_error("RNG");return hex(b,sizeof b);}
std::string digest(const std::string&s){unsigned char b[EVP_MAX_MD_SIZE];unsigned int n=0;if(!EVP_Digest(s.data(),s.size(),b,&n,EVP_sha256(),nullptr))throw std::runtime_error("Digest");return hex(b,n);}
std::string hashPassword(const std::string&pw,std::string salt=""){if(salt.empty())salt=randomToken();unsigned char b[32];if(!PKCS5_PBKDF2_HMAC(pw.data(),(int)pw.size(),(const unsigned char*)salt.data(),(int)salt.size(),600000,EVP_sha256(),32,b))throw std::runtime_error("PBKDF2");return salt+":"+hex(b,32);}
bool verify(const std::string&pw,const std::string&saved){auto h=hashPassword(pw,saved.substr(0,saved.find(':')));return h.size()==saved.size()&&CRYPTO_memcmp(h.data(),saved.data(),h.size())==0;}
std::string str(const J&b,const char*k,size_t max=10000,bool needed=true){check(b.contains(k)?b[k].is_string():!needed,std::string("Перевірте поле: ")+k);auto s=b.value(k,std::string{});check(s.size()<=max&&s.find('\0')==std::string::npos&&(!needed||s.find_first_not_of(" \t\r\n")!=std::string::npos),std::string("Перевірте поле: ")+k);return s;}
int num(const J&b,const char*k){check(b.contains(k)&&b[k].is_number_integer(),std::string("Оберіть поле: ")+k);check(!b[k].is_number_unsigned()||b[k].get<unsigned long long>()<=static_cast<unsigned long long>(std::numeric_limits<int>::max()),"Значення поза допустимими межами");auto value=b[k].get<long long>();check(value>=std::numeric_limits<int>::min()&&value<=std::numeric_limits<int>::max(),"Значення поза допустимими межами");return static_cast<int>(value);}
void imageData(const std::string&value,bool optional=false){
    if(optional&&value.empty())return;
    bool png=value.rfind("data:image/png;base64,",0)==0,jpeg=value.rfind("data:image/jpeg;base64,",0)==0;
    check(png||jpeg,"Зображення має бути PNG або JPEG");
    auto encoded=value.substr(png?22:23);check(!encoded.empty()&&encoded.size()%4==0&&encoded.find_first_not_of("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=")==std::string::npos,"Некоректне зображення");
    auto padding=encoded.find('=');check(padding==std::string::npos||(padding>=encoded.size()-2&&encoded.find_first_not_of("=",padding)==std::string::npos),"Некоректне зображення");
    std::vector<unsigned char> bytes(encoded.size());int size=EVP_DecodeBlock(bytes.data(),reinterpret_cast<const unsigned char*>(encoded.data()),static_cast<int>(encoded.size()));
    check(size>=8,"Некоректне зображення");
    if(png)check(bytes[0]==137&&bytes[1]==80&&bytes[2]==78&&bytes[3]==71&&bytes[4]==13&&bytes[5]==10&&bytes[6]==26&&bytes[7]==10,"Некоректний PNG");
    else check(bytes[0]==255&&bytes[1]==216&&bytes[2]==255,"Некоректний JPEG");
}
std::string lanUrl(){
#ifndef _WIN32
    std::ifstream file("/etc/lemvori-care/address");std::string ip;file>>ip;
    if(std::regex_match(ip,std::regex("[0-9]{1,3}(\\.[0-9]{1,3}){3}")))return "https://"+ip+":8443";
#endif
    return {};
}
void validDate(const std::string&s){check(std::regex_match(s,std::regex("[0-9]{4}-[0-9]{2}-[0-9]{2}")),"Дата: YYYY-MM-DD");auto y=std::stoi(s.substr(0,4)),m=std::stoi(s.substr(5,2)),d=std::stoi(s.substr(8,2));check(std::chrono::year_month_day(std::chrono::year(y),std::chrono::month(m),std::chrono::day(d)).ok(),"Некоректна дата");}
void validTime(const std::string&s){check(s.size()==16&&s[10]=='T',"Дата і час: YYYY-MM-DDTHH:MM");validDate(s.substr(0,10));check(std::regex_match(s.substr(11),std::regex("([01][0-9]|2[0-3]):[0-5][0-9]")),"Некоректний час");}
const J categories={"Військовий/військова","Ветеран/ветеранка","Партнер/партнерка","Дитина","Інше"};
const J questions={"Наскільки спокійно ви почуваєтеся сьогодні?","Наскільки відновлювальним був ваш сон?","Скільки сил ви відчуваєте для щоденних справ?"};
class DB{
PGconn* db=nullptr;
int lastId=0;

static std::string placeholders(const std::string&sql){
    std::string out;out.reserve(sql.size()+16);int n=1;
    for(char ch:sql){if(ch=='?'){out+='$';out+=std::to_string(n++);}else out+=ch;}
    return out;
}
static std::string tableForInsert(const std::string&sql){
    std::smatch m;std::regex r(R"(^\s*INSERT\s+INTO\s+([a-zA-Z_][a-zA-Z0-9_]*))",std::regex::icase);
    return std::regex_search(sql,m,r)?m[1].str():"";
}
static bool hasSerialId(const std::string&table){
    static const std::vector<std::string> tables={"users","families","patients","rooms","appointments","consultations","shift_reports","assessments","audit","outbox","admin_notes","discharge_summaries","backup_events","patient_courses","patient_referrals","patient_documents","supervisions","waiting_list","consultation_addenda","patient_progress","rehabilitation_goals","rehabilitation_goal_updates","center_document_templates"};
    return std::find(tables.begin(),tables.end(),table)!=tables.end();
}
static std::string arg(const J&v){
    if(v.is_boolean())return v.get<bool>()?"true":"false";
    if(v.is_number_integer())return std::to_string(v.get<long long>());
    if(v.is_number_float())return std::to_string(v.get<double>());
    if(v.is_string())return v.get<std::string>();
    return {};
}
void ensure(PGresult*r,const char*context){
    if(!r)throw std::runtime_error(std::string(context)+": PostgreSQL returned no result");
    auto status=PQresultStatus(r);
    if(status==PGRES_COMMAND_OK||status==PGRES_TUPLES_OK)return;
    const char*state=PQresultErrorField(r,PG_DIAG_SQLSTATE);
    std::string stateCode=state?state:"";
    std::string message=PQresultErrorMessage(r)?PQresultErrorMessage(r):context;
    PQclear(r);
    if(stateCode.rfind("23",0)==0)throw Error(409,"Такий запис уже існує або пов’язані дані некоректні");
    throw std::runtime_error(std::string(context)+": "+message);
}
public:
explicit DB(const std::string&connection){
    db=PQconnectdb(connection.c_str());
    if(!db||PQstatus(db)!=CONNECTION_OK){
        std::string message=db?PQerrorMessage(db):"PostgreSQL connection failed";
        if(db){PQfinish(db);db=nullptr;}
        throw std::runtime_error(message);
    }
    if (PQsetClientEncoding(db, "UTF8") != 0) {
        std::string message = PQerrorMessage(db);
        PQfinish(db); db = nullptr;
        throw std::runtime_error(message);
    }
    exec(Schema);
}
~DB(){if(db)PQfinish(db);}
DB(const DB&)=delete;
void exec(const std::string&s){
    PGresult*r=PQexec(db,s.c_str());
    ensure(r,"Database operation failed");
    PQclear(r);
}
J query(const std::string&s,const J&args=J::array()){
    std::string sql=s;
    auto table=tableForInsert(sql);
    bool autoReturn=hasSerialId(table)&&sql.find("RETURNING")==std::string::npos&&sql.find("returning")==std::string::npos;
    if(autoReturn)sql+=" RETURNING id";
    sql=placeholders(sql);

    std::vector<std::string> storage;storage.reserve(args.size());
    std::vector<const char*> values;values.reserve(args.size());
    for(const auto&a:args){
        if(a.is_null()){storage.emplace_back();values.push_back(nullptr);}
        else{storage.push_back(arg(a));values.push_back(storage.back().c_str());}
    }

    PGresult*r=PQexecParams(db,sql.c_str(),static_cast<int>(values.size()),nullptr,values.data(),nullptr,nullptr,0);
    ensure(r,"Database query failed");
    J rows=J::array();
    if(PQresultStatus(r)==PGRES_TUPLES_OK){
        for(int row=0;row<PQntuples(r);++row){
            J item=J::object();
            for(int col=0;col<PQnfields(r);++col){
                std::string key=PQfname(r,col);
                if(PQgetisnull(r,row,col)){item[key]=nullptr;continue;}
                std::string value=PQgetvalue(r,row,col);
                Oid type=PQftype(r,col);
                try{
                    if(type==16)item[key]=(value=="t"||value=="true"||value=="1");
                    else if(type==20||type==21||type==23)item[key]=std::stoll(value);
                    else if(type==700||type==701||type==1700)item[key]=std::stod(value);
                    else item[key]=value;
                }catch(...){item[key]=value;}
            }
            rows.push_back(item);
        }
    }
    if(autoReturn&&!rows.empty()&&rows[0].contains("id"))lastId=rows[0]["id"].get<int>();
    PQclear(r);
    return rows;
}
int id()const{return lastId;}
};
struct Transaction{DB&db;bool done=false;explicit Transaction(DB&d):db(d){db.exec("BEGIN");}void commit(){db.exec("COMMIT");done=true;}~Transaction(){if(!done)try{db.exec("ROLLBACK");}catch(...){}}};
std::string patientNumber(DB&d){
    for(int attempt=0;attempt<200;++attempt){
        auto value=10000+(std::stoul(randomToken().substr(0,8),nullptr,16)%90000);
        auto code=std::to_string(value);
        if(d.query("SELECT id FROM patients WHERE patient_no=?",{code}).empty())return code;
    }
    throw std::runtime_error("Cannot allocate patient number");
}

// Additional per-user restrictions only DENY existing rights. They can never
// grant access beyond the server's current allow() role checks.
const std::vector<std::string>& accessModules(){
 static const std::vector<std::string> modules{
  "patients","appointments","clinical","rehabilitation",
  "documents","reports","messages","roster"
 };
 return modules;
}
std::string moduleForApi(const std::string&path){
 auto starts=[&](const char*prefix){return path.rfind(prefix,0)==0;};
 if(starts("/api/patients/")){
  if(path.find("/orders")!=std::string::npos)return "clinical";
  if(path.ends_with("/documents"))return "documents";
  if(path.ends_with("/draft"))return "clinical";
  if(path.ends_with("/rehab-goals")||path.ends_with("/courses")||(path.find("/courses/")!=std::string::npos && path.ends_with("/plan"))||path.ends_with("/referrals")||path.ends_with("/progress"))return "rehabilitation";
  if(path.ends_with("/appointments"))return "appointments";
 }
 if(starts("/api/consultations")||starts("/api/assessments")||starts("/api/consultation-drafts")
    ||starts("/api/clinical"))return "clinical";
 if(path=="/api/consent-policy")return "documents";
 if(starts("/api/discharges")||starts("/api/document-templates")
    ||(starts("/api/patients/")&&path.ends_with("/requests"))||starts("/api/patient-documents")||starts("/api/documents")
    ||starts("/api/document-export"))return "documents";
 if(starts("/api/patient-courses")||starts("/api/rehabilitation")
    ||starts("/api/patient-referrals")||starts("/api/courses")||starts("/api/rehab-goals")||starts("/api/referrals"))return "rehabilitation";
 if(path=="/api/patients"||starts("/api/patients/")||path=="/api/patient-directory"
    ||path=="/api/families"||starts("/api/families/"))return "patients";
 if(starts("/api/appointments")||path=="/api/shift-workspace"
    ||path=="/api/workday/home"||path=="/api/slots"
    ||starts("/api/waiting-list")||starts("/api/reminders")||starts("/api/operations/handover")||path=="/api/tv/call"||path=="/api/tv/candidates")return "appointments";
 if(path=="/api/stats"||starts("/api/reports")
    ||starts("/api/shift-reports")||starts("/api/report-")||starts("/api/supervisions"))return "reports";
 if(starts("/api/staff-messages")||starts("/api/messages")||starts("/api/staff/messages")||path=="/api/staff/recipients")return "messages";
 if(starts("/api/shift-psychologists")||starts("/api/psychologists"))return "roster";
 return "";
}
void allow(const J&u,std::initializer_list<std::string> roles){check(std::find(roles.begin(),roles.end(),u.at("role").get<std::string>())!=roles.end(),"Недостатньо прав",403);}
void audit(DB&d,const J&u,const std::string&event,const std::string&entity,int id){d.query("INSERT INTO audit(user_id,event,entity,entity_id,created) VALUES(?,?,?,?,?)",{u.at("id"),event,entity,id,now()});}
J getPatient(DB&d,const J&u,int id){allow(u,{"admin","reception","psychologist"});auto rows=d.query("SELECT p.*,f.name family,u.name psychologist FROM patients p LEFT JOIN families f ON f.id=p.family_id JOIN users u ON u.id=p.psychologist_id WHERE p.id=?",{id});check(!rows.empty(),"Пацієнта не знайдено",404);auto p=rows[0];check(u["role"]!="psychologist"||p["psychologist_id"]==u["id"],"Недостатньо прав",403);
check(u["role"]!="reception"||p["status"]!="archived","Архівна картка доступна в кабінеті адміністратора",403);if(u["role"]!="admin")p.erase("admin_note");return p;}
J workflow(DB&d){return d.query("SELECT * FROM workflow_settings WHERE id=1")[0];}
int timeMinutes(const std::string&s){return std::stoi(s.substr(0,2))*60+std::stoi(s.substr(3,2));}
std::string clockTime(int minutes){std::ostringstream out;out<<std::setfill('0')<<std::setw(2)<<minutes/60<<":"<<std::setw(2)<<minutes%60;return out.str();}
bool workingDay(const J&policy,const std::string&date){validDate(date);auto ymd=std::chrono::year_month_day{std::chrono::year(std::stoi(date.substr(0,4))),std::chrono::month(std::stoi(date.substr(5,2))),std::chrono::day(std::stoi(date.substr(8,2)))};auto day=std::chrono::weekday(std::chrono::sys_days(ymd)).iso_encoding();return policy["working_days"].get<std::string>().find(char('0'+day))!=std::string::npos;}
#include "workflow_events.h"
J book(DB&d,const J&u,const J&b,int id=0){bool updating=id!=0;allow(u,{"admin","reception"});
const auto requestKey=updating?std::string{}:str(b,"client_key",80,false);
if(!requestKey.empty()){
 check(std::regex_match(requestKey,std::regex("[a-zA-Z0-9-]{16,80}")),"Некоректний ключ запису");
 const auto receipt=d.query("SELECT appointment_id,fingerprint FROM appointment_requests WHERE user_id=? AND client_key=?",{u["id"],requestKey});
 if(!receipt.empty()){
  check(receipt[0]["fingerprint"]==digest(b.dump()),"Цей запит уже збережено з іншими даними. Оновіть календар перед новим записом.",409);
  return {{"id",receipt[0]["appointment_id"]},{"already_saved",true}};
 }
}
int psy=num(b,"psychologist_id"),room=num(b,"room_id");check(!d.query("SELECT id FROM users WHERE id=? AND role='psychologist' AND active=TRUE FOR UPDATE",{psy}).empty(),"Оберіть психолога");check(!d.query("SELECT id FROM rooms WHERE id=? AND active=TRUE",{room}).empty(),"Оберіть кабінет");auto start=str(b,"start",16),end=str(b,"end",16),kind=str(b,"kind",20);auto requestedStatus=b.contains("status")?str(b,"status",20):"scheduled";auto bookingNote=str(b,"note",2000,false);validTime(start);validTime(end);check(start<end&&start.substr(0,10)==end.substr(0,10),"Кінець має бути пізніше початку в межах дня");auto rosterPolicy=d.query("SELECT psychologist_roster_enabled FROM shift_days WHERE shift_date=? AND closed_at IS NULL",{start.substr(0,10)});if(!rosterPolicy.empty()&&rosterPolicy[0]["psychologist_roster_enabled"].get<bool>())check(!d.query("SELECT psychologist_id FROM psychologist_shift_roster WHERE shift_date=? AND psychologist_id=? AND removed_at=''",{start.substr(0,10),psy}).empty(),"Психолог не включений до поточної зміни. Попросіть адміністратора оновити список",409);auto policy=workflow(d);check(workingDay(policy,start.substr(0,10)),"Центр не працює в цей день");check(start.substr(11)>=policy["opening_time"].get<std::string>()&&end.substr(11)<=policy["closing_time"].get<std::string>(),"Запис поза годинами роботи центру");check(b.contains("patient_ids")&&b["patient_ids"].is_array()&&!b["patient_ids"].empty()&&b["patient_ids"].size()<=30,"Оберіть від 1 до 30 учасників");auto ids=b["patient_ids"];check(kind=="group"||kind=="family"||((kind=="individual"||kind=="child"||kind=="crisis")&&ids.size()==1),"Некоректний тип запису");if(id){auto old=d.query("SELECT status FROM appointments WHERE id=?",{id});check(!old.empty(),"Запис не знайдено",404);if(!b.contains("status"))requestedStatus=old[0]["status"].get<std::string>();check((old[0]["status"]=="scheduled"||old[0]["status"]=="draft"||old[0]["status"]=="confirmed")&&d.query("SELECT id FROM consultations WHERE appointment_id=?",{id}).empty(),"Цей запис уже не можна переносити",409);}check(requestedStatus=="draft"||requestedStatus=="scheduled"||requestedStatus=="confirmed","Для нового/редагованого запису доступні статуси draft, scheduled або confirmed");
check(d.query("SELECT id FROM appointments WHERE status NOT IN ('cancelled','no_show') AND id!=? AND start<? AND \"end\">? AND (psychologist_id=? OR room_id=?)",{id,end,start,psy,room}).empty(),"Психолог або кабінет уже зайняті",409);
for(auto&pid:ids){check(pid.is_number_integer(),"Некоректний учасник");auto p=getPatient(d,u,pid.get<int>());check(p["psychologist_id"]==psy,"Психолог має бути призначений усім учасникам");check(d.query("SELECT a.id FROM appointments a JOIN attendees t ON a.id=t.appointment_id WHERE t.patient_id=? AND a.status NOT IN ('cancelled','no_show') AND a.id!=? AND a.start<? AND a.\"end\">?",{pid,id,end,start}).empty(),"Пацієнт має інший запис у цей час",409);}
if(id){d.query("UPDATE appointments SET psychologist_id=?,room_id=?,start=?,\"end\"=?,kind=?,status=?,note=? WHERE id=?",{psy,room,start,end,kind,requestedStatus,bookingNote,id});d.query("DELETE FROM attendees WHERE appointment_id=?",{id});}else{d.query("INSERT INTO appointments(psychologist_id,room_id,start,\"end\",kind,status,note,created_by,created) VALUES(?,?,?,?,?,?,?,?,?)",{psy,room,start,end,kind,requestedStatus,bookingNote,u["id"],now()});id=d.id();}
for(auto&pid:ids){d.query("INSERT INTO attendees VALUES(?,?)",{id,pid});}
if(!requestKey.empty())d.query("INSERT INTO appointment_requests(user_id,client_key,appointment_id,fingerprint,created) VALUES(?,?,?,?,?)",{u["id"],requestKey,id,digest(b.dump()),now()});
workflowEvent(d,u,requestedStatus=="draft"?"appointment.draft":updating?"appointment.updated":"appointment.created",id);audit(d,u,"save","appointment",id);d.query("INSERT INTO outbox(event,payload,created) VALUES(?,?,?)",{"appointment.saved",J({{"appointment_id",id}}).dump(),now()});return {{"id",id}};}

#include "care_features.h"
#include "rehabilitation.h"
#include "workday_home.h"
#include "patient_directory.h"
#include "patient_visits.h"

J recordArrival(DB& db, const J& actor, int appointment, int patient) {
    auto rows = db.query("UPDATE attendees SET arrived_at=?,arrived_by=? "
                         "WHERE appointment_id=? AND patient_id=? AND arrived_at='' RETURNING arrived_at",
                         {now(), actor["id"], appointment, patient});
    if (!rows.empty()) {
        audit(db, actor, "arrival", "appointment", appointment);
        workflowEvent(db, actor, "patient.arrived", appointment, patient);
        return rows[0]["arrived_at"];
    }
    return db.query("SELECT arrived_at FROM attendees WHERE appointment_id=? AND patient_id=?",
                    {appointment, patient})[0]["arrived_at"];
}

#include "discharge_workflow.h"
#include "document_templates.h"
#include "patient_consents.h"
#include "patient_documents.h"
#include "clinic_workspaces.h"
J saveConsultation(DB& db,const J& u,const J& b,const J* actor=nullptr) {
    allow(u,{"psychologist"});
    const int pid=num(b,"patient_id"),aid=num(b,"appointment_id");
    getPatient(db,u,pid);
    const auto referral=consultationReferral(b);
    const auto clientKey=str(b,"client_key",80,false);
    if(!referral.is_null()) check(!clientKey.empty(),"Потрібен ключ консультації з направленням");
    if(!clientKey.empty()) {
        check(std::regex_match(clientKey,std::regex("[a-zA-Z0-9-]{16,80}")),"Некоректний ключ консультації");
        auto previous=db.query("SELECT * FROM consultations WHERE psychologist_id=? AND client_key=?",{u["id"],clientKey});
        if(!previous.empty()) {
            auto saved=previous[0];
            check(saved["patient_id"]==pid&&saved["appointment_id"]==aid,"Ключ уже використано для іншого запису",409);
            const auto linked=db.query("SELECT id,destination_type,destination_name,reason FROM patient_referrals WHERE consultation_id=?",{saved["id"]});
            if(!linked.empty()) saved["referral"]=linked[0];
            saved["risk_flags"]=J::parse(saved["risk_flags"].get<std::string>());
            check(consultationFingerprint(saved)==consultationFingerprint(b),
                  "Консультацію вже збережено з іншими даними. Відкрийте історію консультацій.",409);
            J result={{"id",saved["id"]},{"already_saved",true}};
            if(!linked.empty()) result["referral_id"]=linked[0]["id"];
            return result;
        }
    }
    if(b.contains("draft_version")) {
        const int revision=num(b,"draft_version");
        auto draft=db.query("SELECT version,payload FROM consultation_drafts WHERE patient_id=? AND user_id=?",{pid,u["id"]});
        check((draft.empty()?0:draft[0]["version"].get<int>())==revision,"Чернетку змінено на іншому пристрої",409);
        if(!draft.empty() && !b.contains("referral"))
            check(consultationReferral(J::parse(draft[0]["payload"].get<std::string>())).is_null(),
                  "Оновіть застосунок для завершення чернетки з направленням",409);
    }
    auto apps=db.query("SELECT a.* FROM appointments a JOIN attendees t ON t.appointment_id=a.id "
                       "WHERE a.id=? AND a.psychologist_id=? AND t.patient_id=? "
                       "AND a.status IN ('scheduled','confirmed') AND t.visit_status=''",{aid,u["id"],pid});
    check(!apps.empty(),"Немає доступного запису для консультації",403);
    const auto start=apps[0]["start"].get<std::string>();
    check(start<=now().substr(0,16),"Майбутню консультацію ще не можна завершити");
    const auto note=str(b,"note",10000,false),work=str(b,"work_done",10000,false);
    check(note.find_first_not_of(" \t\r\n")!=std::string::npos || work.find_first_not_of(" \t\r\n")!=std::string::npos,
          "Опишіть проведену роботу або додайте нотатку");
    auto type=str(b,"consultation_type",40,false);
    if(type.empty()) type="repeat";
    const int duration=b.value("duration_minutes",60);
    check(duration>=10&&duration<=480,"Тривалість консультації: 10–480 хв");
    auto risk=str(b,"risk_level",20,false);
    if(risk.empty()) risk="low";
    check(risk=="low"||risk=="moderate"||risk=="high"||risk=="critical","Некоректний рівень ризику");
    const auto flags=b.value("risk_flags",J::array());
    check(flags.is_array(),"risk_flags має бути масивом");
    db.query("INSERT INTO consultations(patient_id,psychologist_id,appointment_id,note,goals,next_plan,homework,"
             "consultation_type,duration_minutes,request_text,state_text,work_done,recommendations,result_text,"
             "risk_level,risk_flags,created,shift_date) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,"
             "COALESCE((SELECT shift_date FROM shift_days WHERE closed_at IS NULL ORDER BY opened_at DESC LIMIT 1),?))",
             {pid,u["id"],aid,note,str(b,"goals",10000,false),str(b,"next_plan",10000,false),str(b,"homework",10000,false),
              type,duration,str(b,"request_text",10000,false),str(b,"state_text",10000,false),work,
              str(b,"recommendations",10000,false),str(b,"result_text",10000,false),risk,flags.dump(),now(),start.substr(0,10)});
    const int id=db.id();
    J result={{"id",id}};
    if(!referral.is_null()) result["referral_id"]=savePatientReferral(db,u,pid,referral,id,actor);
    if(!clientKey.empty())
        db.query("UPDATE consultations SET client_key=?,request_fingerprint=? WHERE id=?",{clientKey,consultationFingerprint(b),id});
    if(b.contains("draft_version"))
        db.query("UPDATE consultation_drafts SET payload='null',version=version+1,updated=? "
                 "WHERE patient_id=? AND user_id=? AND version=?",{now(),pid,u["id"],num(b,"draft_version")});
    const auto count=db.query("SELECT (SELECT count(*) FROM attendees WHERE appointment_id=?) total,"
                              "((SELECT count(*) FROM consultations WHERE appointment_id=?)+"
                              "(SELECT count(*) FROM attendees WHERE appointment_id=? AND visit_status<>'')) done",{aid,aid,aid})[0];
    if(count["total"]==count["done"]) db.query("UPDATE appointments SET status='completed' WHERE id=?",{aid});
    audit(db,actor?*actor:u,"create","consultation",id);
    workflowEvent(db,actor?*actor:u,"consultation.completed",aid,pid);
    return result;
}

#include "sync_recovery.h"
#include "shift_completion.h"
#include "operations.h"
#include "psychologist_shift_roster.h"
#include "staff_messages.h"
#include "desktop_updates.h"
#include "tv_display.h"
#include "center_access.h"
#include "center_modules.h"
#include "workflow_policy.h"
#include "service_state.h"
#include "shift_handover.h"
#include "patient_orders.h"
#include "patient_course_plan.h"
#include "patient_timeline.h"

J subscriptionSettings(DB& db, const J& user, const std::string& method) {
    allow(user, {"admin"});
    check(method=="GET" || method=="POST", "Метод не дозволений",405);
    const auto origin = subscriptionOrigin();
    const auto current = epoch();
    if (method=="POST") {
        check(!origin.empty(), "Вкажіть HTTPS-адресу Company Control на сервері",409);
        db.query("SELECT pg_advisory_xact_lock(73981649)");
        const auto rows = db.query("SELECT origin,phase,pair_expires FROM online_subscription WHERE id=1 FOR UPDATE");
        if (!rows.empty() && rows[0]["origin"]==origin)
            check(rows[0]["phase"]!="paired", "Сервер уже підключено до Company Control",409);
        const bool waiting = !rows.empty() && rows[0]["origin"]==origin && rows[0]["phase"]=="pairing" &&
            (rows[0]["pair_expires"].get<long long>()>current || rows[0]["pair_expires"]==0);
        if (!waiting) {
            db.query("INSERT INTO online_subscription(id,origin,token,phase,last_attempt) VALUES(1,?,?,'pairing',?) "
                     "ON CONFLICT(id) DO UPDATE SET origin=EXCLUDED.origin,token=EXCLUDED.token,phase='pairing',"
                     "pair_expires=0,pair_code='',checked_at=0,last_attempt=EXCLUDED.last_attempt,grant_json='{}',last_error=''",
                     {origin,randomToken(),current-20});
            audit(db,user,"start_pairing","online_subscription",1);
        }
    }
    const auto rows = db.query("SELECT origin,phase,pair_code,pair_expires,checked_at,last_error,grant_json FROM online_subscription WHERE id=1");
    J response = {{"configured",!origin.empty()},{"origin",origin},{"state","unpaired"}};
    const auto access = onlineSubscriptionAccess(db,installationId(db));
    if (!access.is_null()) response["access"] = access;
    if (rows.empty() || rows[0]["origin"]!=origin) return response;
    const auto& row = rows[0];
    response["state"] = row["phase"];
    response["last_error"] = row["last_error"];
    response["checked_at"] = row["checked_at"];
    const auto grant = J::parse(row["grant_json"].get<std::string>(), nullptr, false);
    if (grant.is_object()) response["subscription_state"] = grant.value("state",std::string{});
    if (row["phase"]=="pairing") {
        const auto expires = row["pair_expires"].get<long long>();
        if (expires>current) {
            response["code"] = row["pair_code"];
            response["pair_expires"] = expires;
        } else if (expires>0) {
            response["state"] = "pairing_expired";
        }
    }
    return response;
}

std::string staffNumber(DB&db,const J&id){
 auto rows=db.query("SELECT staff_number FROM users WHERE id=?",{id});
 if(!rows[0]["staff_number"].is_null())return rows[0]["staff_number"].get<std::string>();
 auto free=db.query("SELECT lpad(n::text,4,'0') value FROM generate_series(1,9999) n WHERE NOT EXISTS(SELECT 1 FROM users WHERE staff_number=lpad(n::text,4,'0')) ORDER BY n LIMIT 1");
 check(!free.empty(),"Номери працівників вичерпано",409);
 auto value=free[0]["value"].get<std::string>();db.query("UPDATE users SET staff_number=? WHERE id=?",{value,id});return value;
}
J mobileProfile(DB&db,J u,const std::string&session){
 auto rows=db.query("SELECT device_id,shift_date,platform FROM sessions WHERE token=?",{session});
 if(u["role"]=="psychologist"&&rows[0]["platform"]=="Android"&&rows[0]["shift_date"]==""&&!rows[0]["device_id"].get<std::string>().empty()){
  auto open=db.query("SELECT shift_date FROM shift_days WHERE closed_at IS NULL ORDER BY opened_at DESC LIMIT 1");auto day=open.empty()?now().substr(0,10):open[0]["shift_date"].get<std::string>();
  if(!open.empty()){
   auto bound=db.query("SELECT user_id FROM shift_device_bindings WHERE shift_date=? AND device_id=?",{day,rows[0]["device_id"]});
   check(bound.empty()||bound[0]["user_id"]==u["id"],"Цей телефон закріплений за іншим психологом до кінця зміни",409);
   db.query("INSERT INTO shift_device_bindings(shift_date,device_id,user_id,created) VALUES(?,?,?,?) ON CONFLICT(shift_date,device_id) DO NOTHING",{day,rows[0]["device_id"],u["id"],now()});
   db.query("UPDATE sessions SET shift_date=? WHERE token=?",{day,session});rows[0]["shift_date"]=day;
  }
 }
 auto settings=db.query("SELECT server_name FROM center_settings WHERE id=1");
 u["staff_number"]=staffNumber(db,u["id"]);u["server_name"]=settings.empty()?"Основний":settings[0]["server_name"];
 u["device_id"]=rows[0]["platform"]=="Android"?rows[0]["device_id"]:J("");
 u["shift_date"]=rows[0]["shift_date"];
 if(u["role"]=="director")u["shift_archive_access"]=db.query("SELECT shift_archive_access FROM users WHERE id=?",{u["id"]})[0]["shift_archive_access"];
 u["shift_bound"]=!rows[0]["shift_date"].get<std::string>().empty();return u;
}

struct App{
DB db;std::mutex mutex;
std::map<std::string,std::vector<long long>> attempts;
long long successfulRequests=0,maxQueueWaitMs=0,maxProcessingMs=0;
explicit App(const std::string&file):db(file){db.query("INSERT INTO installation_identity(id,server_id) VALUES(1,?) ON CONFLICT(id) DO NOTHING",{randomToken()});}
void checkAttempts(const std::string&key){
    auto t=epoch();for(auto it=attempts.begin();it!=attempts.end();){std::erase_if(it->second,[&](auto x){return t-x>300;});if(it->second.empty())it=attempts.erase(it);else ++it;}
    auto it=attempts.find(key);check(it!=attempts.end()||attempts.size()<4096,"Забагато спроб. Зачекайте 5 хвилин.",429);
    check(it==attempts.end()||it->second.size()<10,"Забагато спроб. Зачекайте 5 хвилин.",429);
}
void failedAttempt(const std::string&key){attempts[key].push_back(epoch());}

J route(const httplib::Request&r){
    const auto queued=std::chrono::steady_clock::now();
    std::lock_guard<std::mutex> lock(mutex);
    const auto acquired=std::chrono::steady_clock::now();
    const auto queueMs=std::chrono::duration_cast<std::chrono::milliseconds>(acquired-queued).count();
    Transaction tx(db);
    auto result=dispatch(r);
    tx.commit();
    const auto processMs=std::chrono::duration_cast<std::chrono::milliseconds>(std::chrono::steady_clock::now()-acquired).count();
    ++successfulRequests;
    maxQueueWaitMs=std::max(maxQueueWaitMs,static_cast<long long>(queueMs));
    maxProcessingMs=std::max(maxProcessingMs,static_cast<long long>(processMs));
    return result;
}
J dispatch(const httplib::Request&r){auto path=r.path,method=r.method;J b=J::object();if(method!="GET"){check(r.body.size()<=(path=="/api/desktop-updates"?46137344:path=="/api/mobile-update"?12582912:path=="/api/patients"?67108864:std::regex_match(path,std::regex("/api/patients/[0-9]+/documents"))?16777216:2097152),"Запит завеликий",413);check(r.get_header_value("Content-Type").find("application/json")==0,"Потрібен JSON",415);try{b=J::parse(r.body);}catch(...){throw Error(400,"Некоректний JSON");}check(b.is_object(),"Очікується JSON-об’єкт");}
if(path=="/api/client-status"&&method=="GET")return serviceStatus(db);
if(method!="GET"&&path!="/api/login"&&path!="/api/logout"&&path!="/api/admin/service-state"){auto state=serviceStatus(db);check(state["mode"]!="maintenance","Сервер на обслуговуванні. Запис збережіть у чернетці та повторіть пізніше.",503);}
if(path=="/api/health"&&method=="GET")return {{"server_id",installationId(db)},{"ok",true},{"workflow_events",true},{"version",SOLVIA_VERSION},{"platform",
#ifdef _WIN32
"windows"
#else
"linux"
#endif
}};
static const std::regex retiredKioskCode("/api/appointments/[0-9]+/kiosk-code");
if(path=="/api/kiosk-queue" || path=="/api/kiosk" || path.starts_with("/api/kiosk/") ||
   path=="/api/admin/kiosks" || std::regex_match(path,retiredKioskCode))
    throw Error(410,"Кіоск завершив роботу. Прибуття відмічає реєстратура.");
if(path=="/api/admin/staff-availability")
    throw Error(410,"Цей розділ знято з роботи. Запис ведеться за графіком закладу.");
// Licensing never removes records or prevents sign-in/read/export/renewal.
if(method!="GET" && path!="/api/login" && path!="/api/logout" && path!="/api/license" && path!="/api/subscription") {
 auto access=centerAccess(db);check(access["write_allowed"].get<bool>(),"Право користування Lemvori Care потребує поновлення. Дані доступні для перегляду; зверніться до адміністратора.",402);
}
if(path=="/api/tv/pair"&&method=="POST"){
 auto key="tv-pair:"+r.remote_addr;checkAttempts(key);failedAttempt(key);
 db.query("DELETE FROM tv_pairings WHERE expires<=?",{epoch()});
 check(db.query("SELECT count(*) n FROM tv_pairings")[0]["n"].get<int>()<100,"Забагато запитів підключення",429);
 std::string code;for(int attempt=0;attempt<20;++attempt){code=std::to_string(100000+std::stoul(randomToken().substr(0,8),nullptr,16)%900000);if(db.query("SELECT code FROM tv_pairings WHERE code=?",{code}).empty())break;code.clear();}
 check(!code.empty(),"Не вдалося створити код",503);auto credential=randomToken();
 db.query("INSERT INTO tv_pairings(token_hash,code,expires) VALUES(?,?,?)",{digest(credential),code,epoch()+600});
 return {{"token",credential},{"code",code},{"expires_in",600}};
}
if(path=="/api/tv/pairing"||path=="/api/tv/schedule")return tvPublic(db,r);
if(path=="/api/login"&&method=="POST"){auto ipKey="ip:"+r.remote_addr;checkAttempts(ipKey);auto login=str(b,"login",100),pw=str(b,"password",256),platform=str(b,"platform",40,false),deviceId=str(b,"device_id",160,false),deviceName=str(b,"device_name",160,false);auto accountKey="account:"+digest(login);checkAttempts(accountKey);if(platform.empty())platform="Unknown";if(deviceName.empty())deviceName=platform;auto rows=db.query("SELECT * FROM users WHERE login=? AND active=TRUE",{login});auto dummy=std::string(64,'0')+":"+std::string(64,'0');bool ok=verify(pw,rows.empty()?dummy:rows[0]["password"].get<std::string>());if(rows.empty()||!ok){failedAttempt(ipKey);failedAttempt(accountKey);throw Error(401,"Неправильний логін або пароль");}auto u=rows[0];std::string shiftDate, desktopHash;
if(u["role"]=="psychologist"&&platform!="Android"&&
   (lemvoriLicenseRequired()||platform=="Desktop"||platform=="Windows"||platform=="Linux"||platform=="Web"))
    check(!deviceId.empty() && u["desktop_device_hash"].get<std::string>()==digest(deviceId),
          "Цей ПК має закріпити адміністратор у профілі працівника",403);
if(platform=="Desktop"&&u["role"]=="psychologist")desktopHash=digest(deviceId);
if(platform!="Android"&&(lemvoriLicenseRequired()||platform=="Desktop"||platform=="Windows"||
   platform=="Linux"||platform=="Web"))deviceId.clear();
if(platform=="Android"&&u["role"]=="psychologist"){
 auto shifts=db.query("SELECT shift_date FROM shift_days WHERE closed_at IS NULL ORDER BY opened_at DESC LIMIT 1");auto day=shifts.empty()?now().substr(0,10):shifts[0]["shift_date"].get<std::string>();
 if(!shifts.empty()){
  check(!deviceId.empty(),"Не вдалося визначити телефон",400);
  auto bound=db.query("SELECT user_id FROM shift_device_bindings WHERE shift_date=? AND device_id=?",{day,deviceId});
  check(bound.empty()||bound[0]["user_id"]==u["id"],"Цей телефон закріплений за іншим психологом до кінця зміни",409);
  db.query("INSERT INTO shift_device_bindings(shift_date,device_id,user_id,created) VALUES(?,?,?,?) ON CONFLICT(shift_date,device_id) DO NOTHING",{day,deviceId,u["id"],now()});shiftDate=day;
 }
}
auto token=randomToken();auto clientIp=r.get_header_value("X-Forwarded-For");if(clientIp.empty())clientIp=r.remote_addr;auto comma=clientIp.find(',');if(comma!=std::string::npos)clientIp=clientIp.substr(0,comma);db.query("DELETE FROM sessions WHERE expires<? AND (shift_date='' OR NOT EXISTS(SELECT 1 FROM shift_days WHERE shift_date=sessions.shift_date AND closed_at IS NULL))",{epoch()});// Serialize successful logins for this account, including other API processes.
db.query("SELECT id FROM users WHERE id=? FOR UPDATE",{u["id"]});
db.query("DELETE FROM sessions WHERE user_id=? AND ((shift_date='' AND expires<=?) OR (shift_date<>'' AND NOT EXISTS(SELECT 1 FROM shift_days WHERE shift_date=sessions.shift_date AND closed_at IS NULL)))",{u["id"],epoch()});
if(!desktopHash.empty())db.query("DELETE FROM sessions WHERE user_id=? AND platform='Desktop' AND desktop_workstation_hash=?",{u["id"],desktopHash});
check(db.query("SELECT token FROM sessions WHERE user_id=?",{u["id"]}).empty(),"Цей обліковий запис уже використовується на іншому пристрої. Спочатку завершіть попередній сеанс або зверніться до системного адміністратора.",409);if(!deviceId.empty()){db.query("SELECT pg_advisory_xact_lock(73981643)");auto access=centerAccess(db);if(access.contains("max_devices"))check(db.query("SELECT count(*) n FROM sessions WHERE device_id<>''")[0]["n"].get<long long>()<access["max_devices"].get<int>(),"Досягнуто ліміту телефонів ліцензії",403);}db.query("INSERT INTO sessions(token,user_id,csrf,expires,platform,device_id,device_name,ip_address,created,last_seen) VALUES(?,?,?,?,?,?,?,?,?,?)",{digest(token),u["id"],"",epoch()+workflow(db)["session_hours"].get<int>()*3600,platform,deviceId,deviceName,clientIp,now(),now()});db.query("UPDATE sessions SET shift_date=?,desktop_workstation_hash=? WHERE token=?",{shiftDate,desktopHash,digest(token)});audit(db,u,"login","user",u["id"]);return {{"token",token},{"user",mobileProfile(db,{{"id",u["id"]},{"name",u["name"]},{"role",u["role"]},{"phone",u["phone"]}},digest(token))}};}
if(path.rfind("/api/respond/",0)==0){auto token=path.substr(13);check(token.size()==64,"Недійсне посилання",404);auto rows=db.query("SELECT * FROM assessments WHERE token=? AND expires>? AND completed IS NULL",{digest(token),epoch()});check(!rows.empty(),"Посилання недійсне, прострочене або використане",404);if(method=="GET")return {{"questions",questions},{"title","Самопочуття сьогодні"},{"description","Авторська анкета самоспостереження, не діагностична шкала. 0 — найнижче, 10 — найвище."}};check(method=="POST","Метод не дозволений",405);check(b.contains("answers")&&b["answers"].is_array()&&b["answers"].size()==3,"Потрібно три відповіді");int score=0;for(auto&a:b["answers"]){check(a.is_number_integer()&&a>=0&&a<=10,"Відповіді: 0–10");score+=a.get<int>();}db.query("UPDATE assessments SET answers=?,score=?,completed=? WHERE id=?",{b["answers"].dump(),score,now(),rows[0]["id"]});return {{"ok",true}};}
auto bearer=r.get_header_value("Authorization");
check(bearer.rfind("Bearer ",0)==0,"Увійдіть у систему",401);
// Serialize shift transitions and report enrollment before locking any staff session.
if(path=="/api/shift-day"||path=="/api/shift-completion"||
   (path=="/api/shift-reports"&&method=="POST")||(path=="/api/reception-access"&&method=="POST"))
    db.query("SELECT pg_advisory_xact_lock(471305)");
auto token=digest(bearer.substr(7));auto rows=db.query("SELECT u.id,u.name,u.role,u.phone FROM sessions s JOIN users u ON u.id=s.user_id WHERE s.token=? AND (s.expires>? OR s.shift_date<>'') AND (s.shift_date='' OR EXISTS(SELECT 1 FROM shift_days WHERE shift_date=s.shift_date AND closed_at IS NULL)) AND u.active=TRUE",{token,epoch()});check(!rows.empty(),"Сесія завершилася. Увійдіть знову.",401);auto u=rows[0];db.query("UPDATE sessions SET last_seen=? WHERE token=?",{now(),token});
if(method=="GET"){
 const auto module=moduleForApi(path);
 if((module=="reports" || module=="messages") &&
    !(module=="reports" && path=="/api/shift-reports" && u["role"]=="psychologist")) {
  const auto access=centerAccess(db);
  if(access.value("mode",std::string{})=="online")
   check(centerModuleEnabled(db,module,access),"Модуль недоступний за поточним планом",403);
 }
}
if(method!="GET"){
 const auto module=(path=="/api/shift-reports" && u["role"]=="psychologist")?std::string():moduleForApi(path);
 check(centerModuleEnabled(db,module,centerAccess(db)),"Модуль вимкнено для цього центру або відсутній у ліцензії",403);
}
if(path=="/api/center/modules")return centerModules(db,u,method,b);
if(path=="/api/consent-policy")return patientConsentPolicy(db,u,method,b);
if(u["role"]!="admin"){
 const auto module=(path=="/api/shift-reports" && u["role"]=="psychologist")?std::string():moduleForApi(path);
 if(!module.empty())check(db.query("SELECT 1 FROM user_module_blocks WHERE user_id=? AND module=?",{u["id"],module}).empty(),
    "Адміністратор обмежив доступ до цього розділу",403);
 // The legacy patient-detail projection includes courses, documents and
 // consultation text. Denying those modules must also close this alternate path.
 if((u["role"]!="reception" && std::regex_match(path,std::regex("/api/patients/[0-9]+"))) ||
    (path.find("/progress")!=std::string::npos && path.rfind("/api/patients/",0)==0)){
  for(const auto&privateModule:{"clinical","rehabilitation","documents"})
   check(db.query("SELECT 1 FROM user_module_blocks WHERE user_id=? AND module=?",{u["id"],privateModule}).empty(),
      "Доступ до приватного вмісту картки обмежено адміністратором",403);
 }
}
if(path=="/api/admin/module-permissions"){
 allow(u,{"admin"});
 if(method=="GET"){
  auto users=db.query("SELECT id,name,login,role,job_title,primary_service_code,active FROM users ORDER BY name");
  for(auto&person:users){
   person["blocked_modules"]=J::array();
   auto denied=db.query("SELECT module FROM user_module_blocks WHERE user_id=? ORDER BY module",{person["id"]});
   for(const auto&entry:denied)person["blocked_modules"].push_back(entry["module"]);
  }
  return users;
 }
 check(method=="POST","Метод не дозволений",405);
 const int userId=num(b,"user_id");
 const auto target=db.query("SELECT role FROM users WHERE id=?",{userId});
 check(!target.empty(),"Працівника не знайдено",404);
 check(target[0]["role"]!="admin","Права системного адміністратора тут не змінюються",403);
 check(b.contains("blocked_modules")&&b["blocked_modules"].is_array()
      &&b["blocked_modules"].size()<=accessModules().size(),"Некоректний перелік обмежень",422);
 std::vector<std::string> unique;
 for(const auto&item:b["blocked_modules"]){
  check(item.is_string(),"Некоректний модуль",422);
  auto name=item.get<std::string>();
  check(std::find(accessModules().begin(),accessModules().end(),name)!=accessModules().end(),"Невідомий модуль",422);
  check(std::find(unique.begin(),unique.end(),name)==unique.end(),"Повторений модуль",422);
  unique.push_back(name);
 }
 db.query("DELETE FROM user_module_blocks WHERE user_id=?",{userId});
 for(const auto&name:unique)db.query(
   "INSERT INTO user_module_blocks(user_id,module,blocked_at,blocked_by) VALUES(?,?,?,?)",
   {userId,name,now(),u["id"]});
 audit(db,u,"update_permissions","user",userId);
 return {{"ok",true},{"user_id",userId},{"blocked_modules",unique}};
}
if(path=="/api/my-module-permissions"&&method=="GET"){
 J denied=J::array();
 auto rows=db.query("SELECT module FROM user_module_blocks WHERE user_id=? ORDER BY module",{u["id"]});
 for(const auto&entry:rows)denied.push_back(entry["module"]);
 auto access=centerAccess(db);
 for(const auto&module:careModuleCatalog())if(!centerModuleEnabled(db,module["id"].get<std::string>(),access)&&std::find(denied.begin(),denied.end(),module["id"])==denied.end())denied.push_back(module["id"]);
 return {{"role",u["role"]},{"blocked_modules",denied}};
}
if(path=="/api/subscription") return subscriptionSettings(db,u,method);
if(path=="/api/license"){
 if(method=="GET")return centerAccess(db);
 allow(u,{"admin"});check(method=="POST","Метод не дозволений",405);
 check(centerAccess(db).value("mode",std::string{})!="online","Центр використовує онлайн-підписку",409);
 auto verified=verifyCenterLicense(b,installationId(db));
 check((verified.value("version",1)==2&&verified.value("perpetual",false))||verified["expires_at"].get<long long>()>epoch(),"Ліцензія вже завершилася");
 db.query("INSERT INTO center_license(id,envelope) VALUES(1,?) ON CONFLICT(id) DO UPDATE SET envelope=EXCLUDED.envelope",{b.dump()});
 // Initialize the public center branding from the signed license only on a fresh site.
 db.query("UPDATE center_settings SET center_name=?,short_name=? WHERE id=1 AND center_name='Lemvori Care'",
          {verified["center"],verified["center"]});
 if(verified.contains("workflow")&&!verified["workflow"].empty())applyWorkflowPolicy(db,u,verified["workflow"]);
 audit(db,u,"activate","center_license",1);return centerAccess(db);
}
if(path=="/api/desktop-updates"||path=="/api/desktop-updates/package")return desktopUpdates(db,u,r,b);
if(path=="/api/center-identity"&&method=="GET"){
 auto settings=db.query("SELECT center_name AS name,short_name,city,facility_type,department_name,primary_service_code FROM center_settings WHERE id=1");
 J identity=settings.empty()?J::object():settings[0];
 identity["server_id"]=installationId(db);
 return identity;
}
if(path=="/api/services"){
 allow(u,{"admin","reception","psychologist","director"});
 if(method=="GET")return db.query("SELECT id,code,name,category,active FROM center_services ORDER BY active DESC,name");
 allow(u,{"admin"});check(method=="POST","Метод не дозволений",405);
 auto name=str(b,"name",100),category=str(b,"category",30);
 check(category=="psychology"||category=="medical"||category=="rehabilitation"||category=="creative"||category=="other","Невідома категорія напрямку");
 check(db.query("SELECT count(*) n FROM center_services")[0]["n"].get<long long>()<200,"Досягнуто обмеження у 200 напрямків",409);
 auto code="custom-"+randomToken().substr(0,16);
 auto inserted=db.query("INSERT INTO center_services(code,name,category,active,created) VALUES(?,?,?,TRUE,?) RETURNING id",{code,name,category,now()});
 check(inserted.size()==1&&inserted[0].contains("id"),"Не вдалося підтвердити створення напрямку",500);
 auto id=inserted[0]["id"].get<int>();audit(db,u,"create","center_service",id);return {{"id",id},{"code",code}};
}
if(std::regex_match(path,std::regex("/api/services/[0-9]+"))){
 allow(u,{"admin"});check(method=="PATCH","Метод не дозволений",405);
 int id=std::stoi(path.substr(14));
 auto rows=db.query("SELECT id,name,category,active FROM center_services WHERE id=?",{id});
 check(!rows.empty(),"Напрямок не знайдено",404);
 auto old=rows[0];auto name=b.contains("name")?str(b,"name",100):old["name"].get<std::string>();
 auto category=b.contains("category")?str(b,"category",30):old["category"].get<std::string>();
 check(category=="psychology"||category=="medical"||category=="rehabilitation"||category=="creative"||category=="other","Невідома категорія напрямку");
 check(!b.contains("active")||b["active"].is_boolean(),"Невірна ознака активності");
 bool active=b.contains("active")?b["active"].get<bool>():old["active"].get<bool>();
 db.query("UPDATE center_services SET name=?,category=?,active=?,updated=? WHERE id=?",{name,category,active,now(),id});
 audit(db,u,"update","center_service",id);return {{"ok",true}};
}
if(path=="/api/me"&&method=="GET")return mobileProfile(db,u,token);
if(path=="/api/clinical/desktop-draft-key"&&method=="GET"){
    allow(u,{"psychologist"});
    check(centerModuleEnabled(db,"clinical",centerAccess(db)),"Клінічний модуль недоступний",403);
    check(!db.query("SELECT s.token FROM sessions s JOIN users u ON u.id=s.user_id WHERE s.token=? "
        "AND s.platform='Desktop' AND s.desktop_workstation_hash<>'' AND s.desktop_workstation_hash=u.desktop_device_hash",{token}).empty(),
        "Для чернеток потрібен закріплений робочий ПК",403);
    db.query("INSERT INTO desktop_draft_keys(user_id,secret) VALUES(?,?) ON CONFLICT(user_id) DO NOTHING",{u["id"],randomToken()});
    return {{"key",db.query("SELECT secret FROM desktop_draft_keys WHERE user_id=?",{u["id"]})[0]["secret"]},{"account_id",u["id"]}};
}

if(path=="/api/logout"&&method=="POST"){db.query("DELETE FROM sessions WHERE token=?",{token});return {{"ok",true}};}
if(path=="/api/account/password"&&method=="POST"){
    auto current=str(b,"current_password",256),next=str(b,"new_password",256);
    check(next.size()>=1,"Введіть пароль");
    auto saved=db.query("SELECT password FROM users WHERE id=?",{u["id"]})[0]["password"].get<std::string>();
    auto passwordKey="password:"+std::to_string(u["id"].get<int>());checkAttempts(passwordKey);
    if(!verify(current,saved)){failedAttempt(passwordKey);throw Error(403,"Поточний пароль неправильний");}
    check(current!=next,"Новий пароль має відрізнятися від поточного");
    db.query("UPDATE users SET password=? WHERE id=?",{hashPassword(next),u["id"]});
    db.query("DELETE FROM sessions WHERE user_id=?",{u["id"]});
    audit(db,u,"change_password","user",u["id"].get<int>());return {{"ok",true},{"login_required",true}};
}
if(path=="/api/settings/workflow"){if(method=="GET")return workflow(db);check(method=="PATCH","Метод не дозволений",405);return applyWorkflowPolicy(db,u,b);}

if(path=="/api/staff/recipients"||path=="/api/staff/messages"||std::regex_match(path,std::regex("/api/staff/messages/[0-9]+/(delivered|read)")))return staffMessages(db,u,r,b,token);
// This authorization controls reception PCs; Android shift bindings stay unchanged.
if(path=="/api/reception-access"){
    allow(u,{"admin","reception","director"});
    auto today=now().substr(0,10);
    if(method=="GET"){
        auto rows=db.query("SELECT a.*,u.name granted_by_name FROM reception_access a JOIN users u ON u.id=a.granted_by WHERE access_date=?",{today});
        J result={{"access_date",today},{"server_time",now()},{"allowed",false}};
        if(!rows.empty()){result=rows[0];result["server_time"]=now();result["allowed"]=result["enabled"].get<bool>()&&result["starts_at"].get<std::string>()<=now().substr(0,16);}
        return result;
    }
    allow(u,{"admin"});check(method=="POST","Метод не дозволений",405);
    auto date=str(b,"access_date",10),time=str(b,"start_time",5);validDate(date);validTime(date+"T"+time);
    check(date>=today,"Дозвіл не можна надати за минулий день");bool enabled=b.value("enabled",true);
    db.query("INSERT INTO reception_access(access_date,starts_at,granted_by,granted_at,enabled) VALUES(?,?,?,?,?) ON CONFLICT(access_date) DO UPDATE SET starts_at=EXCLUDED.starts_at,granted_by=EXCLUDED.granted_by,granted_at=EXCLUDED.granted_at,enabled=EXCLUDED.enabled",{date,date+"T"+time,u["id"],now(),enabled});
    if(enabled&&db.query("SELECT shift_date FROM shift_days WHERE closed_at IS NULL LIMIT 1").empty())
        db.query("INSERT INTO shift_days(shift_date,opened_by,opened_at,closed_by,closed_at) VALUES(?,?,?,NULL,NULL) ON CONFLICT(shift_date) DO UPDATE SET opened_by=EXCLUDED.opened_by,opened_at=EXCLUDED.opened_at,closed_by=NULL,closed_at=NULL,report_round=shift_days.report_round+1",{today,u["id"],now()});
    audit(db,u,enabled?"grant_access":"revoke_access","reception_access",0);return {{"ok",true}};
}
bool receptionWrite=path=="/api/tv/call"||path=="/api/patients"||path.rfind("/api/patients/",0)==0||path=="/api/families"||path.rfind("/api/families/",0)==0||path=="/api/appointments"||path.rfind("/api/appointments/",0)==0||path=="/api/waiting-list"||path.rfind("/api/waiting-list/",0)==0||path=="/api/operations/handover"||path.rfind("/api/operations/handover/",0)==0;
if(u["role"]=="reception"&&method!="GET"&&receptionWrite){
    auto access=db.query("SELECT access_date FROM reception_access WHERE access_date=? AND enabled=TRUE AND starts_at<=?",{now().substr(0,10),now().substr(0,16)});
    check(!access.empty(),"Адміністратор має надати доступ реєстратурі на сьогодні",423);
}
if(path=="/api/clinical/shift-archive"&&method=="GET"){
    check(centerModuleEnabled(db,"clinical",centerAccess(db)),"Клінічний модуль недоступний",403);
    return clinicalShiftArchive(db,u,r);
}
if(u["role"]!="admin"&&!path.starts_with("/api/shift-completion")&&path!="/api/shift-day"&&path!="/api/mobile-update"&&path!="/api/mobile-update/apk"&&path!="/api/mobile-status"&&path!="/api/mobile-recovery"){auto openShift=db.query("SELECT shift_date FROM shift_days WHERE closed_at IS NULL LIMIT 1");check(!openShift.empty(),"Робоча зміна ще не відкрита або вже завершена адміністратором",423);}
if(path.rfind("/api/admin/tv-displays",0)==0||path=="/api/tv/candidates"||path=="/api/tv/call")return tvAdmin(db,u,r,b);
if(path=="/api/mobile-recovery"||path=="/api/admin/recovery"||std::regex_match(path,std::regex("/api/admin/recovery/[0-9]+")))return syncRecovery(db,u,r,b,token);
if(path=="/api/document-templates"||std::regex_match(path,std::regex("/api/document-templates/[0-9]+")))return documentTemplateApi(db,u,r,b);
if(std::regex_match(path,std::regex("/api/patients/[0-9]+/rehab-goals"))||std::regex_match(path,std::regex("/api/rehab-goals/[0-9]+")))return rehabilitation(db,u,r,b);
if(path=="/api/shift-psychologists")return psychologistShiftRoster(db,u,r,b);
if(path=="/api/mobile-status"||path=="/api/admin/devices"||path=="/api/shift-readiness"||std::regex_match(path,std::regex("/api/appointments/[0-9]+/(start|attendance)"))||std::regex_match(path,std::regex("/api/consultations/[0-9]+/addenda"))||std::regex_match(path,std::regex("/api/patients/[0-9]+/progress")))return operations(db,u,r,b,token);
if(path=="/api/admin/sessions"&&method=="GET"){allow(u,{"admin"});db.query("DELETE FROM sessions WHERE expires<? AND (shift_date='' OR NOT EXISTS(SELECT 1 FROM shift_days WHERE shift_date=sessions.shift_date AND closed_at IS NULL))",{epoch()});return db.query("SELECT s.token session_id,s.user_id,u.name,u.role,s.platform,CASE WHEN u.role='psychologist' AND s.platform<>'Android' THEN '' ELSE s.device_id END device_id,s.device_name,s.ip_address,s.created,s.last_seen,s.expires,(s.last_seen::timestamp >= now()-interval '2 minutes') online FROM sessions s JOIN users u ON u.id=s.user_id ORDER BY online DESC,s.last_seen DESC");}
if(std::regex_match(path,std::regex("/api/admin/sessions/[0-9a-f]{64}"))&&method=="DELETE"){allow(u,{"admin"});auto sid=path.substr(20);check(sid!=token,"Власну сесію завершіть кнопкою «Вийти»",409);auto rows=db.query("SELECT user_id FROM sessions WHERE token=?",{sid});check(!rows.empty(),"Сесію вже завершено",404);db.query("DELETE FROM sessions WHERE token=?",{sid});audit(db,u,"terminate","session",rows[0]["user_id"].get<int>());return {{"ok",true}};}
if(path=="/api/reminders"&&method=="GET"){allow(u,{"admin","psychologist"});auto settings=db.query("SELECT appointment_reminder_minutes FROM center_settings WHERE id=1");int minutes=settings.empty()?30:settings[0]["appointment_reminder_minutes"].get<int>();J args=J::array({std::to_string(minutes)});std::string sql="SELECT a.id,a.start,a.\"end\",a.kind,a.status,us.name psychologist,r.name room,string_agg(p.name,', ' ORDER BY p.name) patients FROM appointments a JOIN users us ON us.id=a.psychologist_id JOIN rooms r ON r.id=a.room_id JOIN attendees t ON t.appointment_id=a.id JOIN patients p ON p.id=t.patient_id WHERE a.status IN ('scheduled','confirmed') AND a.start::timestamp BETWEEN now() AND now() + (? || ' minutes')::interval";if(u["role"]=="psychologist"){sql+=" AND a.psychologist_id=?";args.push_back(u["id"]);}sql+=" GROUP BY a.id,us.name,r.name ORDER BY a.start";return db.query(sql,args);}
if(path=="/api/admin/service-state"){allow(u,{"admin"});if(method=="GET")return serviceStatus(db);check(method=="POST","Метод не дозволений",405);return updateServiceStatus(db,u,b);}
if(path=="/api/shift-completion"||path=="/api/shift-completion/history")return shiftCompletion(db,u,r,b);
if(path=="/api/shift-day"){
    if(method=="GET"){
        const auto current=activeReportShift(db);
        const auto day=current.empty()?J(now().substr(0,10)):current["shift_date"];
        const auto shifts=db.query("SELECT sd.*,u.name opened_by_name,c.name closed_by_name FROM shift_days sd "
                                   "JOIN users u ON u.id=sd.opened_by LEFT JOIN users c ON c.id=sd.closed_by WHERE sd.shift_date=?",{day});
        if(shifts.empty())return {{"shift_date",day},{"open",false}};
        if(!current.empty()){
            const auto platform=db.query("SELECT platform FROM sessions WHERE token=?",{token});
            if(!platform.empty()&&(platform[0]["platform"]=="Desktop"||platform[0]["platform"]=="Android"))
                enrollShiftStaff(db,current,u,platform[0]["platform"].get<std::string>());
        }
        auto shift=shifts[0];
        shift["open"]=shift["closed_at"].is_null();
        return shift;
    }
    allow(u,{"admin"});
    check(method=="POST","Метод не дозволений",405);
    const auto current=activeReportShift(db);
    const auto today=now().substr(0,10);
    const auto day=current.empty()?today:current["shift_date"].get<std::string>();
    const auto action=str(b,"action",20);
    if(action=="open"){
        if(current.empty()){
            db.query("INSERT INTO shift_days(shift_date,opened_by,opened_at) VALUES(?,?,?) "
                     "ON CONFLICT(shift_date) DO UPDATE SET opened_by=EXCLUDED.opened_by,opened_at=EXCLUDED.opened_at,"
                     "closed_by=NULL,closed_at=NULL,report_round=shift_days.report_round+1",{day,u["id"],now()});
            audit(db,u,"open","shift",0);
        }
        db.query("INSERT INTO reception_access(access_date,starts_at,granted_by,granted_at,enabled) VALUES(?,?,?,?,TRUE) "
                 "ON CONFLICT(access_date) DO UPDATE SET starts_at=EXCLUDED.starts_at,granted_by=EXCLUDED.granted_by,"
                 "granted_at=EXCLUDED.granted_at,enabled=TRUE",{today,today+"T00:00",u["id"],now()});
        return {{"shift_date",day},{"open",true}};
    }
    check(action=="close","Дія: open або close");
    check(!current.empty(),"Робоча зміна вже закрита",409);
    const auto report=personalShiftReport(db,current,u);
    check(report.contains("submitted_at")&&!report["submitted_at"].is_null(),"Подайте свій звіт перед закриттям зміни.",409);
    check(pendingShiftReports(db,current).empty(),"Не всі працівники подали звіт. Відкрийте «Закрити зміну», щоб переглянути список.",409);
    const auto readiness=shiftReadiness(db,u,day);
    check(readiness["ready"].get<bool>(),"Зміна не готова: перевірте незавершені прийоми та синхронізацію телефонів",409);
    const auto closedAt=now();
    db.query("UPDATE shift_days SET closed_by=?,closed_at=? WHERE shift_date=?",{u["id"],closedAt,day});
    db.query("INSERT INTO shift_backup_jobs(shift_date,closed_at) VALUES(?,?)",{day,closedAt});
    db.query("DELETE FROM sessions WHERE user_id<>?",{u["id"]});
    db.query("DELETE FROM shift_device_bindings WHERE shift_date=?",{day});
    audit(db,u,"close","shift",0);
    return {{"shift_date",day},{"open",false},{"sessions_terminated",true},{"backup_queued",true}};
}
if(path=="/api/meta"&&method=="GET")return {{"workflow",workflow(db)},{"psychologists",db.query("SELECT id,name FROM users WHERE role='psychologist' AND active=TRUE")},{"rooms",db.query("SELECT * FROM rooms WHERE active=TRUE ORDER BY name")},{"categories",categories},{"consultation_types",J::array({"primary","repeat","crisis","individual","family","child","group"})},{"risk_levels",J::array({"low","moderate","high","critical"})}};
if(path=="/api/users"){allow(u,{"admin"});if(method=="GET"){db.query("DELETE FROM sessions WHERE expires<? AND (shift_date='' OR NOT EXISTS(SELECT 1 FROM shift_days WHERE shift_date=sessions.shift_date AND closed_at IS NULL))",{epoch()});return db.query("SELECT u.id,u.name,u.login,u.role,u.phone,u.active,u.primary_service_code,u.job_title,(u.desktop_device_hash<>'') allow_desktop,u.shift_archive_access,coalesce(cs.name,'') primary_service_name,coalesce(s.active_sessions,0) active_sessions,coalesce(s.platforms,'') platforms FROM users u LEFT JOIN center_services cs ON cs.code=u.primary_service_code LEFT JOIN (SELECT user_id,count(*) active_sessions,string_agg(DISTINCT NULLIF(platform,''),', ') platforms FROM sessions GROUP BY user_id) s ON s.user_id=u.id ORDER BY u.name");}check(method=="POST","Метод не дозволений",405);db.query("SELECT pg_advisory_xact_lock(73981642)");auto seatAccess=centerAccess(db);if(seatAccess.contains("max_users"))check(db.query("SELECT count(*) n FROM users WHERE active=TRUE")[0]["n"].get<long long>()<seatAccess["max_users"].get<int>(),"Досягнуто ліміту працівників ліцензії",403);auto role=str(b,"role",20);check(role=="admin"||role=="reception"||role=="psychologist"||role=="director","Невідома роль");auto jobTitle=str(b,"job_title",100,false);auto serviceCode=str(b,"primary_service_code",80,false);if(!serviceCode.empty())check(!db.query("SELECT id FROM center_services WHERE code=? AND active=TRUE",{serviceCode}).empty(),"Оберіть активний напрямок центру",422);auto pw=str(b,"password",256);check(pw.size()>=1,"Введіть пароль");db.query("INSERT INTO users(name,login,password,role,phone,primary_service_code,job_title,desktop_device_hash,shift_archive_access) VALUES(?,?,?,?,?,?,?,?,?)",{str(b,"name",150),str(b,"login",100),hashPassword(pw),role,str(b,"phone",40,false),serviceCode,jobTitle,approvedDesktopHash(b,role),shiftArchivePermission(b,role)});auto id=db.id();audit(db,u,"create","user",id);return {{"id",id}};}
if(std::regex_match(path,std::regex("/api/users/[0-9]+"))&&method=="PATCH"){allow(u,{"admin"});int id=std::stoi(path.substr(11));auto target=db.query("SELECT id,name,login,role,phone,active,primary_service_code,job_title,desktop_device_hash,shift_archive_access FROM users WHERE id=?",{id});check(!target.empty(),"Працівника не знайдено",404);auto current=target[0];auto role=b.contains("role")?str(b,"role",20):current["role"].get<std::string>();check(role=="admin"||role=="reception"||role=="psychologist"||role=="director","Невідома роль");bool active=b.contains("active")?(check(b["active"].is_boolean(),"Некоректний статус"),b["active"].get<bool>()):current["active"].get<bool>();if(active&&!current["active"].get<bool>()){db.query("SELECT pg_advisory_xact_lock(73981642)");auto access=centerAccess(db);if(access.contains("max_users"))check(db.query("SELECT count(*) n FROM users WHERE active=TRUE")[0]["n"].get<long long>()<access["max_users"].get<int>(),"Досягнуто ліміту працівників ліцензії",403);}auto name=b.contains("name")?str(b,"name",150):current["name"].get<std::string>();auto phone=b.contains("phone")?str(b,"phone",40,false):current["phone"].get<std::string>();auto jobTitle=b.contains("job_title")?str(b,"job_title",100,false):current["job_title"].get<std::string>();auto serviceCode=b.contains("primary_service_code")?str(b,"primary_service_code",80,false):current["primary_service_code"].get<std::string>();if(serviceCode!=current["primary_service_code"].get<std::string>()&&!serviceCode.empty())check(!db.query("SELECT id FROM center_services WHERE code=? AND active=TRUE",{serviceCode}).empty(),"Оберіть активний напрямок центру",422);if(current["role"]=="admin"&&(role!="admin"||!active)){auto count=db.query("SELECT count(*) n FROM users WHERE role='admin' AND active=TRUE")[0]["n"].get<long long>();check(count>1,"Не можна вимкнути або змінити роль останнього адміністратора",409);}check(!(id==u["id"].get<int>()&&!active),"Не можна вимкнути власний обліковий запис",409);const auto desktopHash=approvedDesktopHash(b,role,current["desktop_device_hash"].get<std::string>());
const auto archiveAllowed=shiftArchivePermission(b,role,current["shift_archive_access"].get<bool>());
db.query("UPDATE users SET name=?,role=?,phone=?,active=?,primary_service_code=?,job_title=?,desktop_device_hash=?,shift_archive_access=? WHERE id=?",
         {name,role,phone,active,serviceCode,jobTitle,desktopHash,archiveAllowed,id});if(b.contains("password")){auto pw=str(b,"password",256,false);if(!pw.empty()){check(pw.size()>=1,"Введіть пароль");db.query("UPDATE users SET password=? WHERE id=?",{hashPassword(pw),id});db.query("DELETE FROM sessions WHERE user_id=?",{id});}}if(role!=current["role"].get<std::string>()||!active||desktopHash!=current["desktop_device_hash"].get<std::string>()||
   archiveAllowed!=current["shift_archive_access"].get<bool>())db.query("DELETE FROM sessions WHERE user_id=?",{id});audit(db,u,"update","user",id);return {{"ok",true}};}
if(std::regex_match(path,std::regex("/api/users/[0-9]+/sessions"))&&method=="DELETE"){allow(u,{"admin"});int id=std::stoi(path.substr(11));check(id!=u["id"].get<int>(),"Власну сесію завершіть кнопкою «Вийти»",409);auto target=db.query("SELECT id FROM users WHERE id=?",{id});check(!target.empty(),"Працівника не знайдено",404);db.query("DELETE FROM sessions WHERE user_id=?",{id});audit(db,u,"terminate_sessions","user",id);return {{"ok",true}};}
if(path=="/api/rooms"){allow(u,{"admin"});if(method=="GET")return db.query("SELECT * FROM rooms ORDER BY active DESC,name");check(method=="POST","Метод не дозволений",405);auto name=str(b,"name",100);auto code=str(b,"code",30,false),type=str(b,"type",40,false),description=str(b,"description",1000,false);int capacity=b.value("capacity",1);check(capacity>=1&&capacity<=100,"Місткість: 1–100");db.query("INSERT INTO rooms(name,code,type,capacity,description,active) VALUES(?,?,?,?,?,TRUE)",{name,code,type.empty()?"individual":type,capacity,description});auto id=db.id();audit(db,u,"create","room",id);return {{"id",id}};}
if(std::regex_match(path,std::regex("/api/rooms/[0-9]+"))){allow(u,{"admin"});int id=std::stoi(path.substr(11));auto rows=db.query("SELECT * FROM rooms WHERE id=?",{id});check(!rows.empty(),"Кабінет не знайдено",404);if(method=="PATCH"){auto cur=rows[0];auto name=b.contains("name")?str(b,"name",100):cur["name"].get<std::string>();auto code=b.contains("code")?str(b,"code",30,false):cur["code"].get<std::string>();auto type=b.contains("type")?str(b,"type",40,false):cur["type"].get<std::string>();auto description=b.contains("description")?str(b,"description",1000,false):cur["description"].get<std::string>();int capacity=b.value("capacity",cur["capacity"].get<int>());bool active=b.value("active",cur["active"].get<bool>());check(capacity>=1&&capacity<=100,"Місткість: 1–100");db.query("UPDATE rooms SET name=?,code=?,type=?,capacity=?,description=?,active=? WHERE id=?",{name,code,type,capacity,description,active,id});audit(db,u,"update","room",id);return {{"ok",true}};}if(method=="DELETE"){check(db.query("SELECT id FROM appointments WHERE room_id=? AND status NOT IN ('cancelled','completed') LIMIT 1",{id}).empty(),"Кабінет має активні записи. Спочатку перенесіть або скасуйте їх.",409);db.query("DELETE FROM rooms WHERE id=?",{id});audit(db,u,"delete","room",id);return {{"ok",true}};}throw Error(405,"Метод не дозволений");}
if(path=="/api/families"){allow(u,{"admin","reception"});if(method=="GET")return db.query("SELECT f.*, (SELECT count(*) FROM patients p WHERE p.family_id=f.id) member_count FROM families f ORDER BY f.name");check(method=="POST","Метод не дозволений",405);db.query("INSERT INTO families(name) VALUES(?)",{str(b,"name",150)});auto id=db.id();audit(db,u,"create","family",id);return {{"id",id}};}
static const std::regex patientTimelineRoute("/api/patients/[0-9]+/timeline");
if(std::regex_match(path,patientTimelineRoute)){
    check(method=="GET","Метод не дозволений",405);
    return patientTimeline(db,u,r,std::stoi(path.substr(14)));
}
if(std::regex_match(path,std::regex("/api/patients/[0-9]+/appointments"))){check(method=="GET","Метод не дозволений",405);return patientVisits(db,u,r,std::stoi(path.substr(14)));}
if(std::regex_match(path,std::regex("/api/patients/[0-9]+/requests"))){
    check(centerModuleEnabled(db,"documents",centerAccess(db)),"Модуль документів недоступний",403);
    auto id=std::stoi(path.substr(14,path.find("/requests")-14));
    return patientRequests(db,u,method,id,b);
}
if(path=="/api/patient-directory"&&method=="GET")return patientDirectory(db,u,r);
if(path=="/api/patients/possible-matches"&&method=="GET"){
    allow(u,{"admin","reception"});
    const auto name=r.get_param_value("name"), birth=r.get_param_value("dob"), phone=r.get_param_value("phone");
    validDate(birth);
    check(name.size()<=150&&phone.size()<=30,"Некоректні дані для пошуку");
    const std::string activeOnly=u["role"]=="reception"?" AND status<>'archived'":"";
    return db.query("SELECT id,name,patient_no,status FROM patients WHERE dob=? AND "
        "(lower(regexp_replace(btrim(name),'[[:space:]]+',' ','g'))=lower(regexp_replace(btrim(?),'[[:space:]]+',' ','g')) "
        "OR (length(regexp_replace(?,'[^0-9]','','g'))>=7 AND regexp_replace(phone,'[^0-9]','','g')=regexp_replace(?,'[^0-9]','','g')))"+
        activeOnly+" ORDER BY (status='active') DESC,id DESC LIMIT 5",{birth,name,phone,phone});
}
if(path=="/api/patients"){allow(u,{"admin","reception","psychologist"});if(method=="GET"){J args=J::array();std::string sql="SELECT p.*,u.name psychologist,f.name family FROM patients p JOIN users u ON u.id=p.psychologist_id LEFT JOIN families f ON f.id=p.family_id";std::vector<std::string> filters;if(u["role"]=="psychologist"){filters.push_back("p.psychologist_id=?");args.push_back(u["id"]);}if(r.has_param("status")){auto wanted=r.get_param_value("status");if(wanted=="archived"&&u["role"]=="reception")allow(u,{"admin"});check(wanted=="active"||wanted=="archived"||wanted=="completed","Некоректний статус");filters.push_back("p.status=?");args.push_back(wanted);}else{filters.push_back("p.status<>'archived'");}if(!filters.empty()){sql+=" WHERE ";for(size_t i=0;i<filters.size();++i){if(i)sql+=" AND ";sql+=filters[i];}}sql+=" ORDER BY p.created DESC";auto result=db.query(sql,args);if(u["role"]!="admin")for(auto&item:result){item.erase("admin_note");if(u["role"]=="reception")item.erase("referral_source_details");}return result;}check(method=="POST","Метод не дозволений",405);allow(u,{"admin","reception"});auto name=str(b,"name",150),dob=str(b,"dob",10),phone=str(b,"phone",30),cat=str(b,"category",80);validDate(dob);check(dob>="1900-01-01"&&dob<=now().substr(0,10),"Перевірте дату народження");auto digits=std::count_if(phone.begin(),phone.end(),[](unsigned char c){return c>='0'&&c<='9';});check(digits>=7&&digits<=15,"Перевірте номер телефону");check(std::find(categories.begin(),categories.end(),cat)!=categories.end(),"Оберіть категорію");int psy=num(b,"psychologist_id");check(!db.query("SELECT id FROM users WHERE id=? AND role='psychologist' AND active=TRUE",{psy}).empty(),"Оберіть психолога");const auto phoneDigits=std::regex_replace(phone,std::regex("[^0-9]"),"");
const auto normalizedName=db.query("SELECT lower(regexp_replace(btrim(?),'[[:space:]]+',' ','g')) name",{name})[0]["name"].get<std::string>();
db.query("SELECT pg_advisory_xact_lock(hashtextextended(?,0))",{normalizedName+"|"+dob+"|"+phoneDigits});
check(db.query("SELECT id FROM patients WHERE lower(regexp_replace(btrim(name),'[[:space:]]+',' ','g'))=? AND dob=? AND regexp_replace(phone,'[^0-9]','','g')=?",{normalizedName,dob,phoneDigits}).empty(),"Пацієнт із такими даними вже існує",409);J fid=b.value("family_id",J(nullptr));check(fid.is_null()||fid.is_number_integer(),"Некоректна сім’я");auto patientNo=patientNumber(db);validateRegistrationConsents(db,b);auto referralSource=str(b,"referral_source",120,false),referralDetails=str(b,"referral_source_details",1000,false);db.query("INSERT INTO patients(patient_no,name,phone,dob,category,psychologist_id,family_id,family_role,sex,address,status,admin_note,referral_source,referral_source_details,created) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)",{patientNo,name,phone,dob,cat,psy,fid,str(b,"family_role",80,false),str(b,"sex",30,false),str(b,"address",300,false),"active",(u["role"]=="admin"?str(b,"admin_note",2000,false):std::string{}),referralSource,referralDetails,now()});auto id=db.id();db.query("INSERT INTO patient_courses(patient_id,course_no,psychologist_id,started_at,status,reason,created_by,created) VALUES(?,1,?,?,'active',?,?,?)",{id,psy,now().substr(0,10),str(b,"course_reason",1000,false),u["id"],now()});for(const auto&consent:b.value("consents",J::array()))savePatientDocument(db,u,id,consent);audit(db,u,"create","patient",id);return {{"id",id},{"patient_no",patientNo}};}
if(std::regex_match(path,std::regex("/api/patients/[0-9]+"))&&method=="GET"){int id=std::stoi(path.substr(14));auto p=getPatient(db,u,id);const bool reception=u["role"]=="reception";
if(reception){
    const auto full=std::move(p);p=J::object();
    for(const auto &field:{"id","patient_no","name","phone","dob","category","psychologist_id","family_id","family_role",
                           "family","sex","address","status","created","psychologist","referral_source"}){
        if(full.contains(field))p[field]=full[field];
    }
}
p["consent_status"]=patientConsentStatus(db,id);auto lastVisit=db.query("SELECT a.kind FROM appointments a JOIN attendees t ON t.appointment_id=a.id WHERE t.patient_id=? AND a.status NOT IN ('cancelled','no_show','rescheduled') AND a.start<=? ORDER BY a.start DESC,a.id DESC LIMIT 1",{id,now().substr(0,16)});if(!lastVisit.empty())p["last_visit_kind"]=lastVisit[0]["kind"];p["courses"]=patientCourseList(db,u,id);
const auto hidden=reception?db.query("SELECT module FROM user_module_blocks WHERE user_id=?",{u["id"]}):J::array();
if(!reception||std::none_of(hidden.begin(),hidden.end(),[](const J &item){return item["module"]=="documents";})){
    p["documents"]=db.query(std::string("SELECT d.id,d.document_type,d.title,d.status,d.signed_by_name,d.signed_at,d.created,")
        +"us.name created_by_name FROM patient_documents d JOIN users us ON us.id=d.created_by WHERE d.patient_id=?"
        +registrationDocumentFilter(u)+" ORDER BY d.id DESC",{id});
}
if(!reception||std::none_of(hidden.begin(),hidden.end(),[](const J &item){return item["module"]=="rehabilitation";}))
    p["referrals"]=patientReferralList(db,u,id);
if(u["role"]=="psychologist"){p["consultations"]=db.query("SELECT c.*,u.name psychologist FROM consultations c JOIN users u ON u.id=c.psychologist_id WHERE c.patient_id=? AND c.psychologist_id=? ORDER BY c.id DESC",{id,u["id"]});p["assessments"]=db.query("SELECT id,created,completed,score,answers FROM assessments WHERE patient_id=? AND psychologist_id=? ORDER BY id",{id,u["id"]});}else if(u["role"]=="admin"){p["consultations"]=db.query("SELECT c.*,u.name psychologist FROM consultations c JOIN users u ON u.id=c.psychologist_id WHERE c.patient_id=? ORDER BY c.id DESC",{id});p["admin_notes"]=db.query("SELECT n.*,us.name author FROM admin_notes n JOIN users us ON us.id=n.author_id WHERE n.patient_id=? ORDER BY n.id DESC",{id});}if(u["role"]=="admin"||u["role"]=="psychologist"){p["discharges"]=db.query("SELECT d.*,us.name author,ps.name psychologist,v.name approved_by_name FROM discharge_summaries d JOIN users us ON us.id=d.author_id LEFT JOIN users ps ON ps.id=d.psychologist_id LEFT JOIN users v ON v.id=d.approved_by WHERE d.patient_id=? ORDER BY d.id DESC",{id});}if(p.contains("consultations"))for(auto&c:p["consultations"])c["addenda"]=db.query("SELECT a.id,a.reason,a.content,a.created,u.name author FROM consultation_addenda a JOIN users u ON u.id=a.author_id WHERE a.consultation_id=? ORDER BY a.id",{c["id"]});audit(db,u,"read","patient",id);return p;}
if(std::regex_match(path,std::regex("/api/consultation-drafts/[0-9]+/with-referral"))&&method=="PATCH"){
    check(b.contains("payload")&&!consultationReferral(b["payload"]).is_null(),"Вкажіть направлення");
    const int pid=std::stoi(path.substr(std::string("/api/consultation-drafts/").size()));
    return privateDraft(db,u,pid,method,b);
}
if(std::regex_match(path,std::regex("/api/patients/[0-9]+/draft"))){int pid=std::stoi(path.substr(14,path.size()-20));return privateDraft(db,u,pid,method,b);}
if(path=="/api/waiting-list"||path.rfind("/api/waiting-list/",0)==0)return waitingList(db,u,r,b);
if(path=="/api/operations/handover-overdue"||path=="/api/operations/handover"||std::regex_match(path,std::regex("/api/operations/handover/[0-9]+")))return shiftHandover(db,u,r,b);
if(path=="/api/workflow-events")return workflowEvents(db,u,r);
if(path=="/api/workday/home"&&method=="GET")return workdayHome(db,u,r);
if((path=="/api/shift-workspace"||path=="/api/clinical/desktop-visits")&&method=="GET"){
    const bool own=path=="/api/clinical/desktop-visits";
    if(own)allow(u,{"psychologist"});
    else allow(u,{"admin","reception"});
    auto day=r.has_param("date")?r.get_param_value("date"):now().substr(0,10);validDate(day);
    J arguments={day};
    if(own)arguments.push_back(u["id"]);
    const std::string owner=own?" AND a.psychologist_id=?":"";
    std::string consentColumn;
    if(!own && currentConsentPolicy(db)["required"].get<bool>())
        consentColumn=", NOT EXISTS (SELECT 1 FROM center_consent_templates ct WHERE ct.required "
            "AND NOT EXISTS(SELECT 1 FROM patient_documents d WHERE d.patient_id=p.id AND d.document_type=ct.document_type "
            "AND d.status='signed' AND d.consent_version=ct.version "
            "AND d.patient_identity_hash=encode(sha256(convert_to(p.name||chr(10)||p.dob,'UTF8')),'hex') "
            "AND d.source='paper_scan' AND d.paper_signed)) AS consent_complete";
    return db.query("SELECT a.id appointment_id,a.start,a.\"end\",a.kind,a.status,a.room_id,a.psychologist_id,us.name psychologist,r.name room,p.id patient_id,p.patient_no,p.name patient,p.phone,p.category,t.arrived_at,t.started_at,t.visit_status,t.exclusion_reason,COALESCE(c.completed_at,'') completed_at"+consentColumn+" FROM appointments a JOIN users us ON us.id=a.psychologist_id JOIN rooms r ON r.id=a.room_id JOIN attendees t ON t.appointment_id=a.id JOIN patients p ON p.id=t.patient_id LEFT JOIN (SELECT appointment_id,patient_id,max(created) completed_at FROM consultations GROUP BY appointment_id,patient_id) c ON c.appointment_id=a.id AND c.patient_id=p.id WHERE substr(a.start,1,10)=?"+owner+" ORDER BY a.start,a.id,p.name",arguments);
}
if(std::regex_match(path,std::regex("/api/appointments/[0-9]+/arrival"))&&method=="POST"){
    allow(u,{"admin","reception","psychologist"});int id=std::stoi(path.substr(18));int pid=num(b,"patient_id");
    auto rows=db.query("SELECT a.start,a.status,a.psychologist_id,t.arrived_at FROM appointments a JOIN attendees t ON t.appointment_id=a.id WHERE a.id=? AND t.patient_id=? AND t.visit_status=''",{id,pid});
    check(!rows.empty(),"Пацієнта немає в цьому прийомі",404);
    if(u["role"]=="psychologist")check(rows[0]["psychologist_id"]==u["id"],"Це прийом іншого психолога",403);
    check(rows[0]["start"].get<std::string>().substr(0,10)==now().substr(0,10),"Прибуття можна відмітити лише за сьогодні",409);
    check(rows[0]["status"]=="scheduled"||rows[0]["status"]=="confirmed","Цей прийом уже не очікує прибуття",409);
    check(db.query("SELECT id FROM consultations WHERE appointment_id=? AND patient_id=?",{id,pid}).empty(),"Консультацію вже завершено",409);
    return {{"ok",true},{"arrived_at",recordArrival(db,u,id,pid)}};
}
std::smatch extensionMatch;
static const std::regex patientCoursePlanPattern("/api/patients/([0-9]+)/courses/([0-9]+)/plan");
if(std::regex_match(path,extensionMatch,patientCoursePlanPattern))
    return patientCoursePlan(db,u,method,std::stoi(extensionMatch[1]),std::stoi(extensionMatch[2]));
static const std::regex patientOrderPattern("/api/patients/([0-9]+)/orders(?:/([0-9]+)(/attachments(?:/([0-9]+))?)?)?");
if(std::regex_match(path,extensionMatch,patientOrderPattern))
    return patientOrders(db,u,r,b,std::stoi(extensionMatch[1]),
        extensionMatch[2].matched?std::stoi(extensionMatch[2]):0,
        extensionMatch[4].matched?std::stoi(extensionMatch[4]):0,extensionMatch[3].matched);
if(path=="/api/appointments"){allow(u,{"admin","reception","psychologist"});if(method=="POST")return book(db,u,b);check(method=="GET","Метод не дозволений",405);auto day=r.has_param("date")?r.get_param_value("date"):now().substr(0,10);validDate(day);J args={day};std::string sql="SELECT a.*,u.name psychologist,r.name room FROM appointments a JOIN users u ON u.id=a.psychologist_id JOIN rooms r ON r.id=a.room_id WHERE substr(start,1,10)=?";if(u["role"]=="psychologist"){sql+=" AND a.psychologist_id=?";args.push_back(u["id"]);}auto apps=db.query(sql+" ORDER BY start",args);
if(u["role"]=="reception")for(auto &appointment:apps){appointment.erase("note");appointment.erase("cancellation_reason");}
for(auto&a:apps)a["patients"]=db.query(std::string("SELECT p.id,p.name,p.patient_no,t.arrived_at,t.started_at,t.visit_status,")+(u["role"]=="reception"?"'' AS exclusion_reason":"t.exclusion_reason")+",COALESCE(c.created,'') completed_at FROM attendees t JOIN patients p ON p.id=t.patient_id LEFT JOIN consultations c ON c.appointment_id=t.appointment_id AND c.patient_id=t.patient_id WHERE t.appointment_id=?",{a["id"]});return apps;}
if(std::regex_match(path,std::regex("/api/appointments/[0-9]+"))&&method=="PATCH"){allow(u,{"admin","reception"});int id=std::stoi(path.substr(18));auto status=b.value("status","");if(status=="cancelled"||status=="no_show"){auto a=db.query("SELECT status FROM appointments WHERE id=?",{id});check(!a.empty(),"Запис не знайдено",404);check(db.query("SELECT id FROM consultations WHERE appointment_id=?",{id}).empty(),"Проведений або частково проведений запис не можна змінити",409);db.query("UPDATE appointments SET status=?,cancellation_reason=? WHERE id=?",{status,str(b,"cancellation_reason",1000,false),id});audit(db,u,status=="cancelled"?"cancel":"no_show","appointment",id);if(a[0]["status"]!=status)workflowEvent(db,u,status=="cancelled"?"appointment.cancelled":"appointment.no_show",id);return {{"ok",true}};}return book(db,u,b,id);}
if(path=="/api/slots"&&method=="GET"){
    allow(u,{"admin","reception"});auto day=r.get_param_value("date");validDate(day);
    int psy=std::stoi(r.get_param_value("psychologist_id")),room=std::stoi(r.get_param_value("room_id"));
    check(!db.query("SELECT id FROM users WHERE id=? AND active=TRUE AND role='psychologist'",{psy}).empty(),"Оберіть психолога");
    check(!db.query("SELECT id FROM rooms WHERE id=? AND active=TRUE",{room}).empty(),"Оберіть кабінет");
    auto rosterPolicy=db.query("SELECT psychologist_roster_enabled FROM shift_days WHERE shift_date=? AND closed_at IS NULL",{day});
    if(!rosterPolicy.empty()&&rosterPolicy[0]["psychologist_roster_enabled"].get<bool>())check(!db.query("SELECT psychologist_id FROM psychologist_shift_roster WHERE shift_date=? AND psychologist_id=? AND removed_at=''",{day,psy}).empty(),"Психолог не на зміні",409);
    auto policy=workflow(db);J slots=J::array();if(!workingDay(policy,day))return slots;
    auto opens=policy["opening_time"].get<std::string>(), closes=policy["closing_time"].get<std::string>();
    int duration=r.has_param("duration_minutes")?std::stoi(r.get_param_value("duration_minutes")):policy["default_duration_minutes"].get<int>();check(duration>=15&&duration<=240,"Тривалість: 15–240 хвилин");
    int excluded=0;
    if(r.has_param("exclude_appointment_id")){
        const auto raw=r.get_param_value("exclude_appointment_id");
        check(!raw.empty()&&raw.size()<=9&&raw.find_first_not_of("0123456789")==std::string::npos,"Некоректний номер прийому");
        excluded=std::stoi(raw);check(excluded>0,"Некоректний номер прийому");
        auto rows=db.query("SELECT status FROM appointments WHERE id=?",{excluded});
        check(!rows.empty(),"Запис не знайдено",404);
        check((rows[0]["status"]=="scheduled"||rows[0]["status"]=="confirmed"||rows[0]["status"]=="draft")&&db.query("SELECT id FROM consultations WHERE appointment_id=?",{excluded}).empty(),"Цей запис уже не можна переносити",409);
    }
    auto busy=db.query("SELECT start,\"end\" FROM appointments WHERE status NOT IN ('cancelled','no_show') AND id!=? AND substr(start,1,10)=? AND (psychologist_id=? OR room_id=?)",{excluded,day,psy,room});
    for(int t=timeMinutes(opens);t+duration<=timeMinutes(closes);t+=policy["slot_step_minutes"].get<int>()){
        auto start=day+"T"+clockTime(t),end=day+"T"+clockTime(t+duration);bool free=true;
        for(auto&a:busy)if(a["start"].get<std::string>()<end&&a["end"].get<std::string>()>start)free=false;
        if(free)slots.push_back(clockTime(t));
    }return slots;
}
if((path=="/api/consultations"||path=="/api/consultations/with-referral")&&method=="POST"){
    const bool withReferral=path=="/api/consultations/with-referral";
    check(withReferral==!consultationReferral(b).is_null(),"Перевірте направлення консультації");
    if(withReferral) {
        check(centerModuleEnabled(db,"rehabilitation",centerAccess(db)),"Модуль направлень недоступний",403);
        check(db.query("SELECT 1 FROM user_module_blocks WHERE user_id=? AND module='rehabilitation'",{u["id"]}).empty(),
              "Адміністратор обмежив доступ до направлень",403);
    }
    return saveConsultation(db,u,b);
}
if(path=="/api/assessments"&&method=="POST"){allow(u,{"psychologist"});int pid=num(b,"patient_id");getPatient(db,u,pid);auto tok=randomToken();db.query("INSERT INTO assessments(patient_id,psychologist_id,token,created,expires) VALUES(?,?,?,?,?)",{pid,u["id"],digest(tok),now(),epoch()+604800});int id=db.id();audit(db,u,"assign","assessment",id);return {{"id",id},{"link","/assessment#"+tok}};}
if(path=="/api/mobile-update"||path=="/api/mobile-update/apk"){
    allow(u,{"admin","reception","psychologist","director"});
    auto configured=environmentUtf8("SOLVIA_MOBILE_UPDATE_DIR");
#ifdef _WIN32
    if(configured.empty()){auto data=environmentUtf8("ProgramData");check(!data.empty(),"Немає ProgramData",500);configured=data+"/QureMed/Solvia/mobile-updates";}
#else
    if(configured.empty())configured="/var/lib/solvia/mobile-updates";
#endif
    auto root=std::filesystem::path(configured);auto current=root/"current.json";J published=J::object();
    if(std::filesystem::exists(current)){std::ifstream input(current);input>>published;}
    if(path=="/api/mobile-update/apk"){
        check(method=="GET","Метод не дозволений",405);
        auto sha=r.has_param("sha")?r.get_param_value("sha"):std::string();check(std::regex_match(sha,std::regex("[a-f0-9]{64}")),"Некоректний ідентифікатор APK",400);
        auto apk=root/(sha+".apk");check(std::filesystem::is_regular_file(apk),"APK відсутній",404);
        return {{"apk_file",apk.string()}};
    }
    if(method=="GET"){if(published.empty())return {{"available",false}};auto pilot=published.value("rollout_user_ids",J::array());if(u["role"]!="admin"&&!pilot.empty()&&std::find(pilot.begin(),pilot.end(),u["id"])==pilot.end())return {{"available",false}};published["available"]=true;return published;}
    allow(u,{"admin"});check(method=="POST","Метод не дозволений",405);
    auto code=num(b,"version_code");check(code>0,"Некоректна версія");auto name=str(b,"version_name",50),package=str(b,"package_name",100),sha=str(b,"sha256",64),encoded=str(b,"apk_base64",12000000);
    check(package=="com.quremed.solvia","Потрібен робочий APK Lemvori Care",400);
    check(std::regex_match(sha,std::regex("[a-f0-9]{64}")),"Некоректна контрольна сума",400);
    check(encoded.size()%4==0&&encoded.find_first_not_of("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=")==std::string::npos,"Некоректний APK",400);
    auto padding=encoded.find('=');check(padding==std::string::npos||(padding>=encoded.size()-2&&encoded.find_first_not_of("=",padding)==std::string::npos),"Некоректний APK",400);
    std::vector<unsigned char> data(encoded.size());int size=EVP_DecodeBlock(data.data(),reinterpret_cast<const unsigned char*>(encoded.data()),static_cast<int>(encoded.size()));
    if(!encoded.empty()&&encoded.back()=='=')size--;if(encoded.size()>1&&encoded[encoded.size()-2]=='=')size--;
    check(size>4&&size<=8*1024*1024&&data[0]=='P'&&data[1]=='K',"APK: максимум 8 МБ",400);
    auto bytes=std::string(reinterpret_cast<const char*>(data.data()),size);check(digest(bytes)==sha,"Контрольна сума APK не збігається",400);
    check(published.empty()||code>published.value("version_code",0)||(code==published.value("version_code",0)&&sha==published.value("sha256",std::string())),"Версія має бути новішою за опубліковану",409);
    auto pilot=b.value("rollout_user_ids",J::array());check(pilot.is_array()&&pilot.size()<=200,"Некоректна пробна група");for(auto&id:pilot){check(id.is_number_integer(),"Некоректний працівник");check(!db.query("SELECT id FROM users WHERE id=? AND active=TRUE AND role='psychologist'",{id}).empty(),"Оберіть активних психологів");}
    auto release=J{{"rollout_user_ids",pilot},{"version_code",code},{"version_name",name},{"package_name",package},{"sha256",sha},{"size_bytes",size},{"release_notes",str(b,"release_notes",3000,false)}};
    std::filesystem::create_directories(root);auto apk=root/(sha+".apk");
    if(!std::filesystem::exists(apk)){auto temp=root/(sha+".part");std::ofstream output(temp,std::ios::binary);output.write(bytes.data(),bytes.size());output.close();check(output.good(),"Не вдалося зберегти APK",500);std::filesystem::rename(temp,apk);}
    auto temp=root/"current.part";{std::ofstream output(temp);output<<release.dump(2);output.close();check(output.good(),"Не вдалося зберегти опис версії",500);}
#ifdef _WIN32
    if(std::filesystem::exists(current))std::filesystem::remove(current);
#endif
    std::filesystem::rename(temp,current);audit(db,u,"publish","mobile_update",code);return {{"ok",true},{"version_code",code}};
}
if(path=="/api/local-ca"&&method=="GET"){
    allow(u,{"admin"});
    // Export only the installed public CA, never a private key or a client-supplied path.
    std::unique_ptr<BIO,decltype(&BIO_free)> input(BIO_new_file("/usr/local/share/ca-certificates/lemvori-care-local-ca.crt","rb"),BIO_free);
    check(bool(input),"Локальний CA не встановлено на сервері",404);
    std::unique_ptr<X509,decltype(&X509_free)> cert(PEM_read_bio_X509(input.get(),nullptr,nullptr,nullptr),X509_free);
    check(bool(cert)&&X509_check_ca(cert.get())>0,"Некоректний кореневий сертифікат",500);
    std::unique_ptr<EVP_PKEY,decltype(&EVP_PKEY_free)> publicKey(X509_get_pubkey(cert.get()),EVP_PKEY_free);
    check(bool(publicKey)&&X509_NAME_cmp(X509_get_subject_name(cert.get()),X509_get_issuer_name(cert.get()))==0&&X509_verify(cert.get(),publicKey.get())==1,
          "Сертифікат не є самопідписаним Root CA",500);
    std::unique_ptr<BIO,decltype(&BIO_free)> output(BIO_new(BIO_s_mem()),BIO_free);
    check(bool(output)&&PEM_write_bio_X509(output.get(),cert.get())==1,"Не вдалося експортувати CA",500);
    char* data=nullptr; const long size=BIO_get_mem_data(output.get(),&data);
    check(size>0&&size<=65536,"Некоректний розмір CA",500);
    unsigned char fingerprint[EVP_MAX_MD_SIZE];unsigned int fingerprintSize=0;
    check(X509_digest(cert.get(),EVP_sha256(),fingerprint,&fingerprintSize)==1,"Не вдалося обчислити відбиток CA",500);
    return {{"certificate_pem",std::string(data,static_cast<size_t>(size))},{"sha256",hex(fingerprint,fingerprintSize)}};
}
if(path=="/api/mobile-config"&&method=="GET"){
    allow(u,{"admin"});
    auto rows=db.query("SELECT * FROM center_settings WHERE id=1");
    check(!rows.empty(),"Спочатку збережіть налаштування центру",409);
    auto settings=rows[0];auto mode=settings.value("connection_mode",std::string("local"));
    const bool lanOnly=r.has_param("lan")&&r.get_param_value("lan")=="1";
    check(!lanOnly||mode=="local","Спочатку збережіть профіль локального сервера",409);
    auto url=mode=="vps"?settings.value("vps_api_url",std::string()):settings.value("local_api_url",std::string());
    if(url.empty()&&mode!="vps")url=lanUrl();
    while(!url.empty()&&url.back()=='/')url.pop_back();
    check(std::regex_match(url,std::regex("https://[A-Za-z0-9.-]+(:[0-9]{1,5})?")),"Для телефона збережіть HTTPS адресу сервера без шляху",400);
    auto host=url.substr(8);auto colon=host.find(':');
    if(colon!=std::string::npos){auto port=std::stoi(host.substr(colon+1));check(port>=1&&port<=65535,"Порт сервера: 1–65535",400);}
    host=host.substr(0,colon);
    if(r.has_param("stable")&&r.get_param_value("stable")=="1")check(!std::regex_match(host,std::regex("[0-9.]+")),"Для файла без IP збережіть постійне DNS-ім’я сервера в Local API URL або VPS API URL",409);
    check(host!="localhost"&&host!="0.0.0.0"&&host.rfind("127.",0)!=0,"Для телефона потрібна мережева адреса сервера",400);
    return {{"format","quremed.solvia.mobile"},{"version",2},{"server_id",installationId(db)},{"center",settings.value("center_name",std::string("Lemvori Care"))},{"preferred","https"},{"api_url",url},{"https_url",url},{"generated",now()}};
}
if(path=="/api/settings/center"){
    allow(u,{"admin","reception","psychologist","director"});
    if(method=="GET"){
        auto rows=db.query("SELECT * FROM center_settings WHERE id=1");
        auto settings=rows.empty()?J::object():rows[0];
        auto lan=lanUrl();
        if(!lan.empty()&&settings.value("local_api_url",std::string()).empty())settings["local_api_url"]=lan;
        return settings;
    }
    allow(u,{"admin"});
    check(method=="PATCH","Метод не дозволений",405);
    check(b.is_object(),"Очікується об’єкт налаштувань");
    auto rows=db.query("SELECT * FROM center_settings WHERE id=1 FOR UPDATE");
    check(!rows.empty(),"Налаштування центру відсутні",409);
    const auto &existing=rows[0];
    auto settings=existing;
    settings.update(b);

    auto facilityType=str(settings,"facility_type",40,false);
    check(facilityType.empty()||facilityType=="hospital"||facilityType=="psychology_center"||
          facilityType=="rehabilitation_center"||facilityType=="other","Невідомий тип закладу");
    auto departmentName=str(settings,"department_name",240,false);
    auto primaryService=str(settings,"primary_service_code",80,false);
    if(!primaryService.empty()&&primaryService!=existing["primary_service_code"].get<std::string>()){
        check(!db.query("SELECT id FROM center_services WHERE code=? AND active",{primaryService}).empty(),
              "Оберіть активний напрямок роботи");
    }
    auto logo=str(settings,"logo_data",1500000,false);
    imageData(logo,true);
    int reminder=settings.value("appointment_reminder_minutes",30);
    check(reminder>=5&&reminder<=240,"Нагадування: 5–240 хвилин");

    auto connectionMode=str(settings,"connection_mode",20,false);
    if(connectionMode.empty())connectionMode="local";
    check(connectionMode=="local"||connectionMode=="vps","Режим підключення: local або vps");
    auto localUrl=str(settings,"local_api_url",500,false);
    auto vpsUrl=str(settings,"vps_api_url",500,false);
    auto vpsName=str(settings,"vps_name",120,false);
    auto normalizeUrl=[](std::string&value){while(!value.empty()&&value.back()=='/')value.pop_back();};
    if(!localUrl.empty()){
        check(localUrl.rfind("http://",0)==0||localUrl.rfind("https://",0)==0,"Локальна адреса API має починатися з http:// або https://");
        check(localUrl.find(' ')==std::string::npos,"Некоректна локальна адреса API");
        normalizeUrl(localUrl);
    }
    if(!vpsUrl.empty()){
        check(vpsUrl.rfind("https://",0)==0,"VPS API має використовувати HTTPS");
        check(vpsUrl.find(' ')==std::string::npos,"Некоректна адреса VPS API");
        normalizeUrl(vpsUrl);
    }
    if(connectionMode=="vps")check(!vpsUrl.empty(),"Для режиму VPS вкажіть HTTPS адресу API");
    db.query(
        "UPDATE center_settings SET center_name=?,short_name=?,facility_type=?,department_name=?,primary_service_code=?,"
        "address=?,phone=?,email=?,website=?,city=?,director_name=?,admin_name=?,work_hours=?,document_footer=?,"
        "discharge_signatory=?,head_name=?,head_title=?,logo_data=?,appointment_reminder_minutes=?,"
        "connection_mode=?,local_api_url=?,vps_api_url=?,vps_name=?,server_name=?,updated=? WHERE id=1",
        {str(settings,"center_name",200),str(settings,"short_name",100,false),facilityType,departmentName,primaryService,
         str(settings,"address",300,false),str(settings,"phone",100,false),str(settings,"email",200,false),
         str(settings,"website",300,false),str(settings,"city",120,false),str(settings,"director_name",200,false),
         str(settings,"admin_name",200,false),str(settings,"work_hours",200,false),str(settings,"document_footer",2000,false),
         str(settings,"discharge_signatory",200,false),str(settings,"head_name",200,false),str(settings,"head_title",120,false),
         logo,reminder,connectionMode,localUrl,vpsUrl,vpsName,str(settings,"server_name",120),now()});
    audit(db,u,"update","center_settings",1);
    return {{"ok",true},{"connection_mode",connectionMode},{"local_api_url",localUrl},{"vps_api_url",vpsUrl}};
}
if(path=="/api/search"&&method=="GET"){
    allow(u,{"admin","reception","psychologist"});
    auto q=r.has_param("q")?r.get_param_value("q"):"";
    check(q.size()>=2&&q.size()<=100,"Пошук: 2–100 символів");
    auto like="%"+q+"%";
    J args={like,like,like,like};
    std::string sql="SELECT id,patient_no,name,phone,category,status FROM patients WHERE (name ILIKE ? OR phone ILIKE ? OR category ILIKE ? OR patient_no ILIKE ?)";
    if(u["role"]=="psychologist"){sql+=" AND psychologist_id=?";args.push_back(u["id"]);}
    J result;
    result["patients"]=db.query(sql+" ORDER BY name LIMIT 12",args);
    result["families"]=u["role"]=="psychologist"?J::array():db.query("SELECT id,name FROM families WHERE name ILIKE ? ORDER BY name LIMIT 8",{like});
    result["rooms"]=db.query("SELECT id,name,code,type,active FROM rooms WHERE name ILIKE ? OR code ILIKE ? ORDER BY name LIMIT 8",{like,like});
    if(u["role"]=="admin")result["users"]=db.query("SELECT id,name,login,role,active FROM users WHERE name ILIKE ? OR login ILIKE ? ORDER BY name LIMIT 8",{like,like});
    return result;
}
if(std::regex_match(path,std::regex("/api/patients/[0-9]+"))&&method=="PATCH"){allow(u,{"admin","reception"});int id=std::stoi(path.substr(14));auto rows=db.query("SELECT * FROM patients WHERE id=?",{id});check(!rows.empty(),"Пацієнта не знайдено",404);auto p=rows[0];check(u["role"]!="reception"||p["status"]!="archived","Архівна картка доступна в кабінеті адміністратора",403);auto status=b.contains("status")?str(b,"status",30):p["status"].get<std::string>();check(status=="active"||status=="archived"||status=="completed","Некоректний статус");check(status==p["status"].get<std::string>(),"Статус пацієнта змінюється через завершення або відкриття курсу",409);auto name=b.contains("name")?str(b,"name",150):p["name"].get<std::string>();auto phone=b.contains("phone")?str(b,"phone",30):p["phone"].get<std::string>();auto dob=b.contains("dob")?str(b,"dob",10):p["dob"].get<std::string>();validDate(dob);auto category=b.contains("category")?str(b,"category",80):p["category"].get<std::string>();check(dob>="1900-01-01"&&dob<=now().substr(0,10),"Перевірте дату народження");auto digits=std::count_if(phone.begin(),phone.end(),[](unsigned char c){return c>='0'&&c<='9';});check(digits>=7&&digits<=15,"Перевірте номер телефону");check(std::find(categories.begin(),categories.end(),category)!=categories.end(),"Оберіть категорію");int psy=b.contains("psychologist_id")?num(b,"psychologist_id"):p["psychologist_id"].get<int>();if(psy!=p["psychologist_id"].get<int>())check(!db.query("SELECT id FROM users WHERE id=? AND role='psychologist' AND active=TRUE",{psy}).empty(),"Оберіть психолога");J family=b.contains("family_id")?b["family_id"]:p["family_id"];auto referralSource=b.contains("referral_source")?str(b,"referral_source",120,false):p["referral_source"].get<std::string>();auto referralDetails=u["role"]!="reception"&&b.contains("referral_source_details")?str(b,"referral_source_details",1000,false):p["referral_source_details"].get<std::string>();db.query("UPDATE patients SET name=?,phone=?,dob=?,category=?,psychologist_id=?,family_id=?,family_role=?,sex=?,address=?,status=?,admin_note=?,referral_source=?,referral_source_details=? WHERE id=?",{name,phone,dob,category,psy,family,b.contains("family_role")?J(str(b,"family_role",80,false)):p["family_role"],b.contains("sex")?J(str(b,"sex",30,false)):p["sex"],b.contains("address")?J(str(b,"address",300,false)):p["address"],status,u["role"]=="admin"?(b.contains("admin_note")?J(str(b,"admin_note",2000,false)):p["admin_note"]):p["admin_note"],referralSource,referralDetails,id});db.query("UPDATE patient_courses SET psychologist_id=? WHERE patient_id=? AND status='active'",{psy,id});audit(db,u,"update","patient",id);return {{"ok",true}};}
if(path=="/api/admin-notes"){allow(u,{"admin"});check(method=="POST","Метод не дозволений",405);int pid=num(b,"patient_id");getPatient(db,u,pid);auto priority=str(b,"priority",20,false);if(priority.empty())priority="normal";check(priority=="normal"||priority=="important"||priority=="urgent","Некоректний пріоритет");db.query("INSERT INTO admin_notes(patient_id,author_id,note,priority,created) VALUES(?,?,?,?,?)",{pid,u["id"],str(b,"note",5000),priority,now()});int id=db.id();audit(db,u,"create","admin_note",id);return {{"id",id}};}
if(std::regex_match(path,std::regex("/api/discharges/[0-9]+/workflow")))return dischargeWorkflow(db,u,r,b);
if(std::regex_match(path,std::regex("/api/discharges/[0-9]+(/history)?"))){
    allow(u,{"admin","director","psychologist"});int id=std::stoi(path.substr(16));
    auto rows=db.query("SELECT * FROM discharge_summaries WHERE id=? FOR UPDATE",{id});check(!rows.empty(),"Виписку не знайдено",404);auto current=rows[0];
    if(u["role"]=="psychologist"){
        check(current["psychologist_id"]==u["id"],"Доступ тільки відповідальному психологу",403);
        getPatient(db,u,current["patient_id"].get<int>());
    }
    if(path.ends_with("/history")){
        check(method=="GET","Метод не дозволений",405);
        audit(db,u,"read_history","discharge",id);
        return db.query("SELECT r.revision,r.snapshot,r.reason,r.created,u.name author FROM discharge_revisions r JOIN users u ON u.id=r.author_id WHERE discharge_id=? ORDER BY revision DESC",{id});
    }
    check(method=="PATCH","Метод не дозволений",405);
    check(current["workflow_status"]=="draft"||current["workflow_status"]=="legacy","Виписка на погодженні або вже затверджена. Редагування заблоковано",409);
    check(num(b,"revision")==current["revision"].get<int>(),"Виписку вже змінено. Оновіть документ перед збереженням",409);
    auto summary=str(b,"summary",30000),dynamics=str(b,"dynamics",30000,false),recommendations=str(b,"recommendations",30000,false),followup=str(b,"followup",30000,false),reason=str(b,"reason",2000);
    db.query("INSERT INTO discharge_revisions(discharge_id,revision,snapshot,reason,author_id,created) VALUES(?,?,?,?,?,?)",{id,current["revision"],current.dump(),reason,u["id"],now()});
    db.query("UPDATE discharge_summaries SET summary=?,dynamics=?,recommendations=?,followup=?,revision=revision+1,updated=? WHERE id=?",{summary,dynamics,recommendations,followup,now(),id});
    audit(db,u,"edit","discharge",id);return db.query("SELECT * FROM discharge_summaries WHERE id=?",{id})[0];
}
if(path=="/api/discharges"){
if(method=="GET"){
    allow(u,{"admin","director"});
    audit(db,u,"read_list","discharge",0);
    return db.query("SELECT d.*,u.name author,v.name approved_by_name FROM discharge_summaries d JOIN users u ON u.id=d.author_id LEFT JOIN users v ON v.id=d.approved_by ORDER BY d.id DESC LIMIT 500");
}
allow(u,{"admin","psychologist"});check(method=="POST","Метод не дозволений",405);int pid=num(b,"patient_id");auto p=getPatient(db,u,pid);auto from=str(b,"date_from",10),to=str(b,"date_to",10);validDate(from);validDate(to);check(from<=to,"Перевірте період виписки");J dischargeArgs=J::array({pid,from,to});std::string dischargeSql="SELECT c.*,us.name psychologist,a.start appointment_start FROM consultations c JOIN users us ON us.id=c.psychologist_id JOIN appointments a ON a.id=c.appointment_id WHERE c.patient_id=? AND substr(a.start,1,10) BETWEEN ? AND ?";if(u["role"]=="psychologist"){dischargeSql+=" AND c.psychologist_id=?";dischargeArgs.push_back(u["id"]);}dischargeSql+=" ORDER BY a.start,c.id";auto rows=db.query(dischargeSql,dischargeArgs);check(!rows.empty(),"За обраний період немає завершених консультацій для виписки",409);auto count=static_cast<int>(rows.size());auto psychologistId=rows.back()["psychologist_id"];auto psychologist=rows.back()["psychologist"].get<std::string>();std::map<std::string,int> types;std::vector<std::string> work,dynamics,recommendations,followups;for(auto&x:rows){types[x["consultation_type"].get<std::string>()]++;auto addUnique=[](std::vector<std::string>&v,const J&x,const char*k){if(x.contains(k)&&x[k].is_string()){auto s=x[k].get<std::string>();if(!s.empty()&&std::find(v.begin(),v.end(),s)==v.end())v.push_back(s);}};addUnique(work,x,"work_done");addUnique(work,x,"goals");addUnique(dynamics,x,"result_text");addUnique(recommendations,x,"recommendations");addUnique(followups,x,"next_plan");}auto join=[](const std::vector<std::string>&v){std::string out;for(size_t i=0;i<v.size();++i){if(i)out+="\n";out+="- "+v[i];}return out;};auto typeLabel=[](const std::string&value){if(value=="primary")return std::string("первинна");if(value=="repeat")return std::string("повторна");if(value=="crisis")return std::string("кризова");if(value=="individual")return std::string("індивідуальна");if(value=="family")return std::string("сімейна");if(value=="child")return std::string("дитяча");if(value=="group")return std::string("групова");return value;};std::string typeText;for(auto&[k,n]:types){if(!typeText.empty())typeText+=", ";typeText+=typeLabel(k)+" — "+std::to_string(n);}auto consultationWord=[](int n){int n100=n%100,n10=n%10;if(n100>=11&&n100<=14)return std::string("консультацій");if(n10==1)return std::string("консультацію");if(n10>=2&&n10<=4)return std::string("консультації");return std::string("консультацій");};std::string summary="За період з "+from+" по "+to+" у межах психологічного супроводу проведено "+std::to_string(count)+" "+consultationWord(count)+" ("+typeText+").";if(!work.empty())summary+="\n\nОсновні напрями роботи:\n"+join(work);std::string dynamicsText=dynamics.empty()?"У структурованих записах за обраний період окрема динаміка не зафіксована.":join(dynamics);std::string recommendationText=recommendations.empty()?"У структурованих записах за обраний період окремі рекомендації не зафіксовані.":join(recommendations);std::string followupText=followups.empty()?"У структурованих записах за обраний період окремий план подальшого супроводу не зафіксований.":join(followups);auto number=db.query("SELECT nextval('lemvori_discharge_number_seq') n")[0]["n"].get<long long>();check(number>0&&number<=99999,"Вичерпано п’ятизначні номери виписок",409);std::ostringstream documentStream;documentStream<<std::setw(5)<<std::setfill('0')<<number;std::string documentNo=documentStream.str();db.query("INSERT INTO discharge_summaries(patient_id,author_id,psychologist_id,psychologist_name,patient_name,patient_no_snapshot,patient_dob,patient_category,document_no,generated,summary,dynamics,recommendations,followup,consultation_count,date_from,date_to,created,workflow_status) VALUES(?,?,?,?,?,?,?,?,?,TRUE,?,?,?,?,?,?,?,?,'draft')",{pid,u["id"],psychologistId,psychologist,p["name"],p["patient_no"],p["dob"],p["category"],documentNo,summary,dynamicsText,recommendationText,followupText,count,from,to,now()});int id=db.id();audit(db,u,"create","discharge",id);auto center=db.query("SELECT * FROM center_settings WHERE id=1")[0];return {{"id",id},{"document_no",documentNo},{"workflow_status","draft"},{"revision",1},{"consultation_count",count},{"psychologist",psychologist},{"psychologist_name",psychologist},{"patient_name",p["name"]},{"patient_no_snapshot",p["patient_no"]},{"patient_dob",p["dob"]},{"patient_category",p["category"]},{"summary",summary},{"dynamics",dynamicsText},{"recommendations",recommendationText},{"followup",followupText},{"date_from",from},{"date_to",to},{"created",now()},{"patient",p},{"center",center}};}
if(path=="/api/psychology-records"&&method=="GET"){allow(u,{"admin"});auto from=r.has_param("from")?r.get_param_value("from"):now().substr(0,8)+"01",to=r.has_param("to")?r.get_param_value("to"):now().substr(0,10);validDate(from);validDate(to);check(from<=to,"Перевірте період");return db.query("SELECT c.id,c.patient_id,c.psychologist_id,c.appointment_id,c.note,c.goals,c.next_plan,c.homework,c.created,a.start appointment_start,p.name patient,u.name psychologist FROM consultations c JOIN appointments a ON a.id=c.appointment_id JOIN patients p ON p.id=c.patient_id JOIN users u ON u.id=c.psychologist_id WHERE substr(a.start,1,10) BETWEEN ? AND ? ORDER BY a.start DESC,c.created DESC",{from,to});}
if(path=="/api/shift-reports"){allow(u,{"admin","psychologist"});auto today=now().substr(0,10);if(method=="GET"){auto from=r.has_param("from")?r.get_param_value("from"):today.substr(0,8)+"01",to=r.has_param("to")?r.get_param_value("to"):today;validDate(from);validDate(to);check(from<=to,"Перевірте період");if(u["role"]=="psychologist")return db.query("SELECT sr.*,us.name psychologist FROM shift_reports sr JOIN users us ON us.id=sr.psychologist_id WHERE sr.psychologist_id=? AND sr.shift_date BETWEEN ? AND ? ORDER BY sr.shift_date DESC",{u["id"],from,to});return db.query("SELECT sr.*,us.name psychologist FROM shift_reports sr JOIN users us ON us.id=sr.psychologist_id WHERE sr.shift_date BETWEEN ? AND ? ORDER BY sr.shift_date DESC,us.name",{from,to});}check(method=="POST","Метод не дозволений",405);allow(u,{"psychologist"});auto day=str(b,"shift_date",10),summary=str(b,"summary",10000),incidents=str(b,"incidents",10000,false),handover=str(b,"handover",10000,false);validDate(day);check(day<=today,"Не можна подати звіт за майбутню дату");auto metrics=db.query("SELECT count(*) n,count(*) FILTER (WHERE c.consultation_type='primary') primary_count,count(*) FILTER (WHERE c.consultation_type='repeat') repeat_count,count(*) FILTER (WHERE c.consultation_type='crisis') crisis_count,count(*) FILTER (WHERE a.kind='group') group_count,count(*) FILTER (WHERE c.consultation_type='family') family_count FROM consultations c JOIN appointments a ON a.id=c.appointment_id WHERE c.psychologist_id=? AND substr(a.start,1,10)=?",{u["id"],day})[0];auto count=metrics["n"];auto cancelled=db.query("SELECT count(*) n FROM appointments WHERE psychologist_id=? AND substr(start,1,10)=? AND status='cancelled'",{u["id"],day})[0]["n"];bool critical=b.value("critical_cases",false),notifyAdmin=b.value("notify_admin",false),notifyDirector=b.value("notify_director",false);auto existing=db.query("SELECT id FROM shift_reports WHERE psychologist_id=? AND shift_date=?",{u["id"],day});int id=0;if(existing.empty()){db.query("INSERT INTO shift_reports(psychologist_id,shift_date,consultations_count,summary,incidents,handover,primary_count,repeat_count,crisis_count,cancelled_count,group_count,family_count,critical_cases,notify_admin,notify_director,created,updated) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)",{u["id"],day,count,summary,incidents,handover,metrics["primary_count"],metrics["repeat_count"],metrics["crisis_count"],cancelled,metrics["group_count"],metrics["family_count"],critical,notifyAdmin,notifyDirector,now(),now()});id=db.id();}else{id=existing[0]["id"].get<int>();db.query("UPDATE shift_reports SET consultations_count=?,summary=?,incidents=?,handover=?,primary_count=?,repeat_count=?,crisis_count=?,cancelled_count=?,group_count=?,family_count=?,critical_cases=?,notify_admin=?,notify_director=?,updated=? WHERE id=?",{count,summary,incidents,handover,metrics["primary_count"],metrics["repeat_count"],metrics["crisis_count"],cancelled,metrics["group_count"],metrics["family_count"],critical,notifyAdmin,notifyDirector,now(),id});}const auto current=activeReportShift(db);if(!current.empty()&&current["shift_date"]==day)submitShiftReport(db,current,u,b);audit(db,u,"submit","shift_report",id);return {{"id",id},{"consultations_count",count}};}

if(path=="/api/workload"&&method=="GET"){allow(u,{"admin","director"});auto rows=db.query("SELECT u.id,u.name,(SELECT count(*) FROM patients p WHERE p.psychologist_id=u.id AND p.status='active') active_patients,(SELECT count(*) FROM consultations c WHERE c.psychologist_id=u.id AND substr(c.created,1,10)=current_date::text) consultations_today,(SELECT count(*) FROM consultations c WHERE c.psychologist_id=u.id AND c.created::timestamp>=date_trunc('week',now()) AND c.created::timestamp<date_trunc('week',now())+interval '7 days') consultations_week,(SELECT count(*) FROM appointments a WHERE a.psychologist_id=u.id AND a.status='cancelled' AND a.start::timestamp>=date_trunc('week',now()) AND a.start::timestamp<date_trunc('week',now())+interval '7 days') cancellations_week,(SELECT coalesce(round(avg(c.duration_minutes)::numeric,0),0) FROM consultations c WHERE c.psychologist_id=u.id AND c.created::timestamp>=date_trunc('week',now()) AND c.created::timestamp<date_trunc('week',now())+interval '7 days') avg_duration_minutes,round(GREATEST(0::numeric,(?::numeric)-coalesce((SELECT sum(extract(epoch from (a.\"end\"::timestamp-a.start::timestamp)))/3600.0 FROM appointments a WHERE a.psychologist_id=u.id AND substr(a.start,1,10)=current_date::text AND a.status NOT IN ('cancelled','no_show')),0)::numeric),1) free_hours_today FROM users u WHERE u.role='psychologist' AND u.active=TRUE ORDER BY u.name",{workingDay(workflow(db),now().substr(0,10))?(timeMinutes(workflow(db)["closing_time"])-timeMinutes(workflow(db)["opening_time"]))/60.0:0.0});auto week=db.query("SELECT to_char(date_trunc('week',now()),'YYYY-MM-DD') week_start")[0]["week_start"];return {{"today",now().substr(0,10)},{"week_start",week},{"items",rows}};}

if(path=="/api/supervisions"){allow(u,{"admin","director","psychologist"});if(method=="GET"){if(u["role"]=="psychologist")return db.query("SELECT s.*,p.name psychologist,v.name supervisor FROM supervisions s JOIN users p ON p.id=s.psychologist_id JOIN users v ON v.id=s.supervisor_id WHERE s.psychologist_id=? ORDER BY s.scheduled_at DESC",{u["id"]});return db.query("SELECT s.*,p.name psychologist,v.name supervisor FROM supervisions s JOIN users p ON p.id=s.psychologist_id JOIN users v ON v.id=s.supervisor_id ORDER BY s.scheduled_at DESC");}allow(u,{"admin","director"});check(method=="POST","Метод не дозволений",405);int psy=num(b,"psychologist_id");check(!db.query("SELECT id FROM users WHERE id=? AND role='psychologist' AND active=TRUE",{psy}).empty(),"Оберіть психолога");int supervisor=b.contains("supervisor_id")?num(b,"supervisor_id"):u["id"].get<int>();check(!db.query("SELECT id FROM users WHERE id=? AND role IN ('admin','director') AND active=TRUE",{supervisor}).empty(),"Оберіть керівника супервізії");auto scheduled=str(b,"scheduled_at",16);validTime(scheduled);int duration=b.value("duration_minutes",60);check(duration>=30&&duration<=240,"Тривалість супервізії: 30–240 хв");db.query("INSERT INTO supervisions(psychologist_id,supervisor_id,scheduled_at,duration_minutes,status,topic,case_summary,recommendations,created_by,created,updated) VALUES(?,?,?,?,'scheduled',?,'','',?,?,?)",{psy,supervisor,scheduled,duration,str(b,"topic",500,false),u["id"],now(),now()});int id=db.id();audit(db,u,"create","supervision",id);return {{"id",id}};}
if(std::regex_match(path,std::regex("/api/supervisions/[0-9]+"))&&method=="PATCH"){allow(u,{"admin","director","psychologist"});int id=std::stoi(path.substr(18));auto rows=db.query("SELECT * FROM supervisions WHERE id=?",{id});check(!rows.empty(),"Супервізію не знайдено",404);auto x=rows[0];if(u["role"]=="psychologist"){check(x["psychologist_id"]==u["id"],"Недостатньо прав",403);auto caseSummary=b.contains("case_summary")?str(b,"case_summary",10000,false):x["case_summary"].get<std::string>();db.query("UPDATE supervisions SET case_summary=?,updated=? WHERE id=?",{caseSummary,now(),id});}else{auto scheduled=b.contains("scheduled_at")?str(b,"scheduled_at",16):x["scheduled_at"].get<std::string>();validTime(scheduled);int duration=b.value("duration_minutes",x["duration_minutes"].get<int>());check(duration>=30&&duration<=240,"Тривалість супервізії: 30–240 хв");auto status=b.contains("status")?str(b,"status",20):x["status"].get<std::string>();check(status=="scheduled"||status=="completed"||status=="cancelled","Некоректний статус");auto topic=b.contains("topic")?str(b,"topic",500,false):x["topic"].get<std::string>();auto caseSummary=b.contains("case_summary")?str(b,"case_summary",10000,false):x["case_summary"].get<std::string>();auto recommendations=b.contains("recommendations")?str(b,"recommendations",10000,false):x["recommendations"].get<std::string>();db.query("UPDATE supervisions SET scheduled_at=?,duration_minutes=?,status=?,topic=?,case_summary=?,recommendations=?,updated=? WHERE id=?",{scheduled,duration,status,topic,caseSummary,recommendations,now(),id});}audit(db,u,"update","supervision",id);return {{"ok",true}};}

if(std::regex_match(path,std::regex("/api/patients/[0-9]+/courses"))){int pid=std::stoi(path.substr(14,path.find("/courses")-14));auto p=getPatient(db,u,pid);if(method=="GET")return patientCourseList(db,u,pid);allow(u,{"admin","reception"});check(method=="POST","Метод не дозволений",405);check(db.query("SELECT id FROM patient_courses WHERE patient_id=? AND status='active'",{pid}).empty(),"У пацієнта вже є активний курс",409);int psy=b.contains("psychologist_id")?num(b,"psychologist_id"):p["psychologist_id"].get<int>();check(!db.query("SELECT id FROM users WHERE id=? AND role='psychologist' AND active=TRUE",{psy}).empty(),"Оберіть психолога");auto start=b.contains("started_at")?str(b,"started_at",10):now().substr(0,10);validDate(start);auto seq=db.query("SELECT coalesce(max(course_no),0)+1 n FROM patient_courses WHERE patient_id=?",{pid})[0]["n"];db.query("INSERT INTO patient_courses(patient_id,course_no,psychologist_id,started_at,status,reason,created_by,created) VALUES(?,?,?,?,'active',?,?,?)",{pid,seq,psy,start,str(b,"reason",1000,false),u["id"],now()});int id=db.id();db.query("UPDATE patients SET status='active',psychologist_id=? WHERE id=?",{psy,pid});audit(db,u,"create","patient_course",id);return {{"id",id},{"course_no",seq}};}
if(std::regex_match(path,std::regex("/api/courses/[0-9]+"))&&method=="PATCH"){allow(u,{"admin","reception"});int id=std::stoi(path.substr(13));auto rows=db.query("SELECT * FROM patient_courses WHERE id=?",{id});check(!rows.empty(),"Курс не знайдено",404);auto x=rows[0];check(x["status"]=="active","Курс уже завершено",409);auto status=b.contains("status")?str(b,"status",20):"archived";check(status=="completed"||status=="archived","Статус завершення: completed або archived");auto ended=b.contains("ended_at")?str(b,"ended_at",10):now().substr(0,10);validDate(ended);check(ended>=x["started_at"].get<std::string>(),"Дата завершення раніше початку курсу");db.query("UPDATE patient_courses SET ended_at=?,status=?,outcome=? WHERE id=?",{ended,status,str(b,"outcome",5000,false),id});db.query("UPDATE patients SET status=? WHERE id=?",{status=="archived"?"archived":"completed",x["patient_id"]});audit(db,u,"close","patient_course",id);return {{"ok",true}};}

if(std::regex_match(path,std::regex("/api/patients/[0-9]+/documents"))){int pid=std::stoi(path.substr(14,path.find("/documents")-14));getPatient(db,u,pid);if(method=="GET")return db.query("SELECT d.*,us.name created_by_name FROM patient_documents d JOIN users us ON us.id=d.created_by WHERE d.patient_id=?"+registrationDocumentFilter(u)+" ORDER BY d.id DESC",{pid});check(method=="POST","Метод не дозволений",405);return savePatientDocument(db,u,pid,b);}

if(std::regex_match(path,std::regex("/api/patients/[0-9]+/referrals"))){
    const int pid=std::stoi(path.substr(14,path.find("/referrals")-14));
    getPatient(db,u,pid);
    if(method=="GET") return patientReferralList(db,u,pid);
    check(method=="POST","Метод не дозволений",405);
    return {{"id",savePatientReferral(db,u,pid,b)}};
}
if(std::regex_match(path,std::regex("/api/referrals/[0-9]+"))&&method=="PATCH"){allow(u,{"admin","reception","psychologist"});int id=std::stoi(path.substr(15));auto rows=db.query("SELECT * FROM patient_referrals WHERE id=?",{id});check(!rows.empty(),"Направлення не знайдено",404);getPatient(db,u,rows[0]["patient_id"].get<int>());auto status=str(b,"status",20);check(status=="recommended"||status=="sent"||status=="completed"||status=="cancelled","Некоректний статус направлення");db.query("UPDATE patient_referrals SET status=? WHERE id=?",{status,id});audit(db,u,"update","referral",id);return {{"ok",true}};}

if(path=="/api/stats"&&method=="GET"){allow(u,{"admin","director"});auto from=r.has_param("from")?r.get_param_value("from"):now().substr(0,8)+"01",to=r.has_param("to")?r.get_param_value("to"):now().substr(0,10);validDate(from);validDate(to);check(from<=to,"Перевірте період");J statuses=J::object();for(auto&a:db.query("SELECT status,count(*) n FROM appointments WHERE substr(start,1,10) BETWEEN ? AND ? GROUP BY status",{from,to}))statuses[a["status"].get<std::string>()]=a["n"];return {{"total_patients",db.query("SELECT count(*) n FROM patients")[0]["n"]},{"active_patients",db.query("SELECT count(*) n FROM patients WHERE status='active'")[0]["n"]},{"archived_patients",db.query("SELECT count(*) n FROM patients WHERE status='archived'")[0]["n"]},{"new_patients",db.query("SELECT count(*) n FROM patients WHERE substr(created,1,10) BETWEEN ? AND ?",{from,to})[0]["n"]},{"consultations",db.query("SELECT count(*) n FROM consultations WHERE substr(created,1,10) BETWEEN ? AND ?",{from,to})[0]["n"]},{"repeat_visits",db.query("SELECT count(*) n FROM consultations c WHERE substr(c.created,1,10) BETWEEN ? AND ? AND EXISTS(SELECT 1 FROM consultations old WHERE old.patient_id=c.patient_id AND old.id<c.id)",{from,to})[0]["n"]},{"avg_duration_minutes",db.query("SELECT coalesce(round(avg(duration_minutes)::numeric,0),0) n FROM consultations WHERE substr(created,1,10) BETWEEN ? AND ?",{from,to})[0]["n"]},{"active_courses",db.query("SELECT count(*) n FROM patient_courses WHERE status='active'")[0]["n"]},{"completed_courses",db.query("SELECT count(*) n FROM patient_courses WHERE ended_at IS NOT NULL AND substr(ended_at,1,10) BETWEEN ? AND ?",{from,to})[0]["n"]},{"signed_documents",db.query("SELECT count(*) n FROM patient_documents WHERE status='signed' AND substr(signed_at,1,10) BETWEEN ? AND ?",{from,to})[0]["n"]},{"outgoing_referrals",db.query("SELECT count(*) n FROM patient_referrals WHERE substr(created,1,10) BETWEEN ? AND ?",{from,to})[0]["n"]},{"supervisions_completed",db.query("SELECT count(*) n FROM supervisions WHERE status='completed' AND substr(scheduled_at,1,10) BETWEEN ? AND ?",{from,to})[0]["n"]},{"appointments",statuses},{"categories",db.query("SELECT category,count(*) n FROM patients GROUP BY category ORDER BY n DESC,category")},{"referral_sources",db.query("SELECT CASE WHEN referral_source='' THEN 'Не вказано' ELSE referral_source END source,count(*) n FROM patients GROUP BY source ORDER BY n DESC,source")},{"load",db.query("SELECT u.name,count(a.id) appointments,coalesce(round((sum(extract(epoch from (a.\"end\"::timestamp-a.start::timestamp)))/3600.0)::numeric,1),0) hours FROM users u LEFT JOIN appointments a ON a.psychologist_id=u.id AND a.status!='cancelled' AND substr(a.start,1,10) BETWEEN ? AND ? WHERE u.role='psychologist' GROUP BY u.id",{from,to})}};}
if(path=="/api/admin/system"&&method=="GET"){allow(u,{"admin"});auto database=db.query("SELECT current_database() name,current_setting('server_version') version,pg_size_pretty(pg_database_size(current_database())) size");J counts={{"patients",db.query("SELECT count(*) n FROM patients")[0]["n"]},{"active_patients",db.query("SELECT count(*) n FROM patients WHERE status='active'")[0]["n"]},{"users",db.query("SELECT count(*) n FROM users")[0]["n"]},{"consultations",db.query("SELECT count(*) n FROM consultations")[0]["n"]},{"appointments",db.query("SELECT count(*) n FROM appointments")[0]["n"]},{"discharges",db.query("SELECT count(*) n FROM discharge_summaries")[0]["n"]},{"active_sessions",db.query("SELECT count(*) n FROM sessions WHERE expires>extract(epoch from now())::bigint")[0]["n"]}};return {{"lan_url",lanUrl()},{"database",database.empty()?J::object():database[0]},{"counts",counts},{"host_resources",hostResources()},{"api_timing",{{"successful_requests",successfulRequests},{"max_wait_ms",maxQueueWaitMs},{"max_processing_ms",maxProcessingMs}}},{"backup_jobs",db.query("SELECT id,shift_date,state,attempts,last_error,updated::text FROM shift_backup_jobs ORDER BY id DESC LIMIT 10")},{"backups",db.query("SELECT id,action,path,status,details,created FROM backup_events ORDER BY id DESC LIMIT 20")}};}
if(path=="/api/audit"&&method=="GET"){allow(u,{"admin"});return db.query("SELECT a.*,u.name actor FROM audit a LEFT JOIN users u ON u.id=a.user_id ORDER BY a.id DESC LIMIT 100");}
throw Error(404,"Не знайдено");}
};

const char* assessmentHtml=R"HTML(<!doctype html><html lang="uk"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Lemvori Care • Самопочуття</title><link rel="stylesheet" href="/assessment.css"><main><small>Lemvori Care by LemvoriLab</small><h1>Як ви сьогодні?</h1><p>Авторська анкета самоспостереження. Це не діагностична шкала. 0 — найнижче, 10 — найвище.</p><form id="form"></form><p id="status" role="status"></p></main><script src="/assessment.js"></script></html>)HTML";
const char* assessmentJs=R"JS('use strict';const token=location.hash.slice(1);history.replaceState(null,'',location.pathname);const form=document.querySelector('#form'),status=document.querySelector('#status');async function call(method,body){const r=await fetch('/api/respond/'+token,{method,headers:{'Content-Type':'application/json'},body:body?JSON.stringify(body):undefined});const j=await r.json();if(!r.ok)throw Error(j.error);return j;}call('GET').then(j=>{j.questions.forEach((q,i)=>{let label=document.createElement('label');label.textContent=q;let input=document.createElement('select');input.name='q'+i;input.required=true;let empty=new Option('Оберіть відповідь','');input.add(empty);for(let n=0;n<=10;n++)input.add(new Option(n,n));label.append(input);form.append(label)});const b=document.createElement('button');b.textContent='Зберегти відповіді';form.append(b)}).catch(e=>status.textContent=e.message);form.onsubmit=async e=>{e.preventDefault();const b=form.querySelector('button');b.disabled=true;try{await call('POST',{answers:[...form.querySelectorAll('select')].map(x=>Number(x.value))});form.replaceChildren();status.textContent='Дякуємо. Ваші відповіді збережено.'}catch(e){status.textContent=e.message;b.disabled=false}};)JS";
void serve(App&app,httplib::Server&server,const std::string&host,int port,const std::string&uiDir){server.set_file_extension_and_mimetype_mapping("wasm","application/wasm");server.set_payload_max_length(46137344);server.set_read_timeout(10,0);server.set_write_timeout(10,0);server.set_default_headers({{"Cache-Control","no-store"},{"X-Frame-Options","DENY"},{"Permissions-Policy","camera=(), microphone=(), geolocation=()"},{"X-Content-Type-Options","nosniff"},{"Referrer-Policy","no-referrer"},{"Content-Security-Policy","default-src 'self'; script-src 'self' 'wasm-unsafe-eval'; worker-src 'self'; img-src 'self' data:; style-src 'self' 'unsafe-inline'; object-src 'none'; form-action 'self'; frame-ancestors 'none'; base-uri 'none'"},{"Access-Control-Allow-Origin","https://app.solvia.invalid"},{"Access-Control-Allow-Headers","Authorization, Content-Type"},{"Access-Control-Allow-Methods","GET, POST, PATCH, DELETE, OPTIONS"}});
auto desktopCors=[](const httplib::Request&r,httplib::Response&res){
 const auto origin=r.get_header_value("Origin");
 const bool tvPath=r.path=="/api/tv/pair"||r.path=="/api/tv/pairing"||r.path=="/api/tv/schedule";
 const auto configuredTvOrigin=environmentUtf8("SOLVIA_TV_SITE_ORIGIN");
 const bool tvSite=tvPath&&(origin=="https://solvia-tv-display.mykhailoyurkevich123.chatgpt.site"||(!configuredTvOrigin.empty()&&origin==configuredTvOrigin));
 if(origin=="solvia://app"||tvSite){res.headers.erase("Access-Control-Allow-Origin");res.set_header("Access-Control-Allow-Origin",origin);}
 if(tvSite){res.set_header("Access-Control-Allow-Methods","GET, POST, OPTIONS");
  if(r.get_header_value("Access-Control-Request-Private-Network")=="true")res.set_header("Access-Control-Allow-Private-Network","true");}
 res.set_header("Vary","Origin, Access-Control-Request-Private-Network");
};
auto handler=[&](const httplib::Request&r,httplib::Response&res){desktopCors(r,res);if(r.path=="/api/clinical/desktop-draft-key"||r.path=="/api/patients/possible-matches")res.set_header("Cache-Control","no-store");try{auto payload=app.route(r);if(r.path=="/api/desktop-updates/package"&&r.method=="GET"){auto file=payload["desktop_file"].get<std::string>();check(std::filesystem::file_size(file)<=32*1024*1024,"Пакет завеликий",500);std::ifstream input(file,std::ios::binary);std::ostringstream bytes;bytes<<input.rdbuf();check(input.good()||input.eof(),"Не вдалося прочитати пакет",500);res.set_header("Content-Disposition","attachment; filename="+payload["filename"].get<std::string>());res.set_content(bytes.str(),payload["content_type"].get<std::string>());return;}if(r.path=="/api/mobile-update/apk"&&r.method=="GET"){auto file=payload["apk_file"].get<std::string>();check(std::filesystem::file_size(file)<=8*1024*1024,"APK завеликий",500);std::ifstream input(file,std::ios::binary);std::ostringstream bytes;bytes<<input.rdbuf();res.set_header("Content-Disposition","attachment; filename=Lemvori-Care-update.apk");res.set_content(bytes.str(),"application/vnd.android.package-archive");}else if(r.path=="/api/mobile-config"&&r.method=="GET"){res.set_header("Content-Disposition","attachment; filename=Lemvori-Care-Mobile.solvia");res.set_content(payload.dump(2),"application/vnd.solvia.connection+json");}else res.set_content(payload.dump(),"application/json; charset=utf-8");}catch(const Error&e){res.status=e.status;res.set_content(J({{"error",e.what()}}).dump(),"application/json; charset=utf-8");}catch(const J::exception&){res.status=400;res.set_content(J({{"error","Некоректні поля запиту"}}).dump(),"application/json; charset=utf-8");}catch(const std::invalid_argument&){res.status=400;res.set_content(J({{"error","Некоректний ідентифікатор"}}).dump(),"application/json; charset=utf-8");}catch(const std::out_of_range&){res.status=400;res.set_content(J({{"error","Значення поза допустимими межами"}}).dump(),"application/json; charset=utf-8");}catch(const std::exception&){res.status=500;res.set_content(J({{"error","Внутрішня помилка сервера"}}).dump(),"application/json; charset=utf-8");}};
server.Options("/api/.*",[&](const auto&r,auto&res){desktopCors(r,res);res.status=204;});server.Get("/api/.*",handler);server.Post("/api/.*",handler);server.Patch("/api/.*",handler);server.Delete("/api/.*",handler);
server.Get("/tv",[uiDir](const auto&,auto&res){
 auto path=std::filesystem::path(uiDir)/"tv"/"index.html";
 if(uiDir.empty()||!std::filesystem::is_regular_file(path)){res.status=503;res.set_content("Lemvori Care TV: UI package is not installed", "text/plain");return;}
 std::ifstream file(path,std::ios::binary);std::ostringstream data;data<<file.rdbuf();res.set_content(data.str(),"text/html; charset=utf-8");
});
server.Get("/kiosk(?:/.*)?",[](const auto&,auto&res){
    res.status=410;
    res.set_content("Прибуття відмічає реєстратура.", "text/plain; charset=utf-8");
});
server.Get("/assessment",[](const auto&,auto&res){res.set_content(assessmentHtml,"text/html; charset=utf-8");});
server.Get("/assessment.js",[](const auto&,auto&res){res.set_content(assessmentJs,"text/javascript; charset=utf-8");});
server.Get("/assessment.css",[](const auto&,auto&res){res.set_content("body{font:18px system-ui;color:#173c34;background:#f3f5f1;margin:0}main{max-width:540px;margin:7vh auto;padding:40px;background:white;border-radius:24px}small{letter-spacing:3px}h1{font-size:38px}p{line-height:1.7;color:#63756f}label{display:block;margin:24px 0}select,button{display:block;box-sizing:border-box;width:100%;padding:14px;margin-top:12px;border:1px solid #c8d4cd;border-radius:10px;font:inherit}button{background:#195844;color:white;cursor:pointer}","text/css");});
if(!uiDir.empty()&&std::filesystem::exists(std::filesystem::path(uiDir)/"index.html")){server.set_mount_point("/",uiDir);}
std::cout<<"Lemvori Care API: "<<host<<":"<<port<<std::endl;if(!server.listen(host,port))throw std::runtime_error("Cannot start listener");}
int main(int argc,char**argv){try{
if(argc==2&&std::string_view(argv[1])=="--version"){std::cout<<SOLVIA_VERSION<<'\n';return 0;}
std::map<std::string,std::string> args;
for(int i=1;i<argc;++i){std::string k=argv[i];if(k=="--init"||k=="--demo"||k=="--prepare-center"||k=="--init-admin-setup")args[k]="1";else if(i+1<argc)args[k]=argv[++i];else throw std::runtime_error("Missing argument");}
auto envDb=environmentUtf8("LEMVORI_DATABASE_URL");
if(envDb.empty())envDb=environmentUtf8("SOLVIA_DATABASE_URL");
std::string database=args.count("--database")?args["--database"]:envDb;
check(!database.empty(),"LEMVORI_DATABASE_URL (or legacy SOLVIA_DATABASE_URL) or --database is required");
App app(database);
if(args.count("--prepare-center")){
    check(app.db.query("SELECT id FROM users LIMIT 1").empty(),"Центр уже має облікові записи");
    std::cout<<installationId(app.db)<<std::endl;
    return 0;
}
const bool adminSetup=args.count("--init-admin-setup");
if(args.count("--init")||args.count("--demo")||adminSetup){
    Transaction tx(app.db);
    app.db.query("SELECT pg_advisory_xact_lock(73981642)");
    if (!app.db.query("SELECT id FROM users").empty()) {
        check(!args.count("--demo")&&!adminSetup,"Database already initialized");
        std::cout << "Database already initialized; existing accounts preserved\n";
        return 0;
    }
    if(adminSetup){
        std::string document;
        for(char ch;document.size()<=32768&&std::cin.get(ch);)document.push_back(ch);
        check(!document.empty()&&document.size()<=32768,"Некоректний розмір файлу першого адміністратора");
        const auto setup=verifyFirstAdminSetup(J::parse(document),installationId(app.db));
        app.db.query("INSERT INTO users(name,login,password,role) VALUES(?,?,?,?)",
                     {setup["name"],setup["login"],setup["password_hash"],"admin"});
    }else if(args.count("--demo")){
        J users=J::array({J::array({"Administrator","admin","admin"}),J::array({"Reception","reception","reception"}),J::array({"Psychologist","psychologist","psychologist"}),J::array({"Director","director","director"})});
        for(auto&u:users){auto pw=randomToken().substr(0,20);app.db.query("INSERT INTO users(name,login,password,role) VALUES(?,?,?,?)",{u[0],u[1],hashPassword(pw),u[2]});std::cout<<u[1].get<std::string>()<<": "<<pw<<std::endl;}
    }else{
        auto login=environmentUtf8("LEMVORI_ADMIN_LOGIN");
        if(login.empty())login=environmentUtf8("SOLVIA_ADMIN_LOGIN");
        check(std::regex_match(login,std::regex("[A-Za-z0-9._-]{3,64}")),"LEMVORI_ADMIN_LOGIN must contain 3-64 safe characters");
        auto pw=environmentUtf8("LEMVORI_ADMIN_PASSWORD");
        if(pw.empty())pw=environmentUtf8("SOLVIA_ADMIN_PASSWORD");
        check(pw.size()>=12&&pw.size()<=128&&pw.find('\n')==std::string::npos&&pw.find('\r')==std::string::npos,"LEMVORI_ADMIN_PASSWORD must contain 12-128 characters");
        auto name=environmentUtf8("LEMVORI_ADMIN_NAME");
        if(name.empty())name=environmentUtf8("SOLVIA_ADMIN_NAME");
        if(name.empty())name="Administrator";
        app.db.query("INSERT INTO users(name,login,password,role) VALUES(?,?,?,?)",{name,login,hashPassword(pw),"admin"});
    }
    for(auto n:{"Кабінет 1","Кабінет 2","Групова зала"})app.db.query("INSERT INTO rooms(name) VALUES(?)",{n});
    for(auto n:{"payments","reminders","consents","patient_portal","rehaflow"})app.db.query("INSERT INTO module_settings(name) VALUES(?)",{n});
    tx.commit();std::cout<<"Lemvori Care database initialized.\n";return 0;
}
check(!app.db.query("SELECT id FROM users").empty(),"Run Lemvori Care API --init first");
auto host=args.count("--host")?args["--host"]:"127.0.0.1";
int port=args.count("--port")?std::stoi(args["--port"]):8765;
auto ui=args.count("--ui")?args["--ui"]:"ui";
if(args.count("--cert")&&args.count("--key")){httplib::SSLServer server(args["--cert"].c_str(),args["--key"].c_str());check(server.is_valid(),"Cannot load TLS certificate");serve(app,server,host,port,ui);}
else{check(host=="127.0.0.1"||host=="localhost"||host=="::1","Direct LAN access is disabled; use the local HTTPS reverse proxy");httplib::Server server;serve(app,server,host,port,ui);}
return 0;
}catch(const std::exception&e){std::cerr<<e.what()<<std::endl;return 1;}}
