#pragma once

std::string subscriptionOrigin() {
    auto origin = environmentUtf8("LEMVORI_SUBSCRIPTION_HUB_URL");
    if (origin.empty()) {
        std::ifstream config("/etc/lemvori-care/subscription-origin");
        std::getline(config, origin);
    }
    static const std::regex https(
        R"(https://[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?(?:\.[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?)*(?::([1-9][0-9]{0,4}))?)");
    std::smatch parts;
    if (origin.size()>270 || !std::regex_match(origin, parts, https) ||
        (parts[1].matched && std::stoi(parts[1])>65535)) return {};
    return origin;
}

J onlineSubscriptionAccess(DB& db, const std::string& id) {
    const auto rows = db.query("SELECT origin,phase,checked_at,grant_json,confirmed,last_error FROM online_subscription WHERE id=1");
    if (rows.empty() || !rows[0]["confirmed"].get<bool>()) return nullptr;
    const auto& binding = rows[0];
    auto modules = J::array({"patients","documents","consents","appointments","clinical","rehabilitation","roster"});
    J access = {{"mode","online"},{"version",2},{"status","subscription_limited"},{"write_allowed",true},
                {"server_id",id},{"modules",modules}};
    const auto grant = J::parse(binding["grant_json"].get<std::string>(), nullptr, false);
    if (!grant.is_object() || grant.value("server_id",std::string{})!=id) return access;
    const auto current = epoch();
    const auto expires = grant.value("expires_at",0LL);
    const auto checked = binding["checked_at"].get<long long>();
    access["expires_at"] = expires;
    access["plan"] = grant.value("plan",std::string{});
    if (binding["origin"]!=subscriptionOrigin() || binding["phase"]!="paired" ||
        grant.value("state",std::string{})!="active" || expires<=current || checked<=current-72*60*60 || checked>current+300)
        return access;

    access["status"] = current-checked>600 || binding["last_error"]!="" ? "subscription_grace" : "active";
    if (grant.contains("seat_limit") && grant["seat_limit"].is_number_integer())
        access["max_users"] = grant["seat_limit"];
    for (const auto& module : grant.value("modules", J::array()))
        if (module=="reports" || module=="messages") access["modules"].push_back(module);
    return access;
}
