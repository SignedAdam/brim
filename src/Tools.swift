import Foundation

struct Holding: Equatable {
    var tool: Tool
    var provider: Provider
    var location: String?
    var family: Family
    var dead: String?
    var account: String?

    var live: Bool { dead == nil && !family.gone(Date()) }
}

enum ClaudeCode {
    static var user: String { ProcessInfo.processInfo.environment["USER"].flatMap { $0.isEmpty ? nil : $0 } ?? NSUserName() }

    static func payload() -> [String: Any]? {
        guard let raw = Shell.run("/usr/bin/security", ["find-generic-password", "-a", user, "-s", Paths.keychainService, "-w"]) else { return nil }
        return Files.object(Data(raw.utf8))
    }

    static func oauthAccount() -> [String: Any]? {
        Files.object(try? Data(contentsOf: Paths.claudeJSON))?["oauthAccount"] as? [String: Any]
    }

    static func read() -> Holding? {
        guard let c = payload()?["claudeAiOauth"] as? [String: Any] else { return nil }
        let ms = { (k: String) in (c[k] as? Double).map { Date(timeIntervalSince1970: $0 / 1000) } }
        let rt = c["refreshToken"] as? String
        let who = oauthAccount()
        let f = Family(provider: .claude, access: c["accessToken"] as? String ?? "", refresh: rt.flatMap { $0.isEmpty ? nil : $0 },
                       expiresAt: ms("expiresAt"), refreshExpiresAt: ms("refreshTokenExpiresAt"),
                       accountId: who?["accountUuid"] as? String, email: who?["emailAddress"] as? String,
                       orgId: who?["organizationUuid"] as? String, orgName: who?["organizationName"] as? String,
                       scopes: c["scopes"] as? [String], subscriptionType: c["subscriptionType"] as? String,
                       rateLimitTier: c["rateLimitTier"] as? String)
        let dead = f.access.isEmpty || rt == "" ? "signed out" : nil
        return Holding(tool: .claudeCode, provider: .claude, family: f, dead: dead, account: f.key)
    }

    static func install(_ f: Family, profile: [String: Any]) throws -> [Holding] {
        let lock = try RefreshLock()
        defer { lock.release() }
        let old = read()
        let before = payload()
        let json = try? Data(contentsOf: Paths.claudeJSON)
        if let before { try Backup.save("claude-code-keychain", try Files.json(before)) }
        if let json { try Backup.save("claude-code-claude.json", json) }

        var p = before ?? [:]
        p["claudeAiOauth"] = record(f, profile: profile)
        try write(p, expecting: f.access)
        do {
            if let json { try Files.write(try JSONText.replacing("oauthAccount", in: json, with: account(profile)), to: Paths.claudeJSON) }
        } catch {
            if let before { try? write(before, expecting: nil) } else { _ = Shell.run("/usr/bin/security", ["delete-generic-password", "-a", user, "-s", Paths.keychainService]) }
            throw error
        }
        return old.map { [$0] } ?? []
    }

    static func record(_ f: Family, profile: [String: Any]) -> [String: Any] {
        let org = profile["organization"] as? [String: Any] ?? [:]
        let plans = ["claude_max": "max", "claude_pro": "pro", "claude_enterprise": "enterprise", "claude_team": "team"]
        var r: [String: Any] = ["accessToken": f.access, "refreshToken": f.refresh ?? "", "expiresAt": Stamp.ms(f.expiresAt),
                                "scopes": f.scopes ?? Claude.scopes]
        if let d = f.refreshExpiresAt { r["refreshTokenExpiresAt"] = Stamp.ms(d) }
        r["subscriptionType"] = f.subscriptionType ?? (org["organization_type"] as? String).flatMap { plans[$0] } ?? NSNull()
        r["rateLimitTier"] = f.rateLimitTier ?? org["rate_limit_tier"] as? String ?? NSNull()
        return r
    }

    static func account(_ profile: [String: Any]) -> [String: Any] {
        let a = profile["account"] as? [String: Any] ?? [:]
        let o = profile["organization"] as? [String: Any] ?? [:]
        var r: [String: Any] = [:]
        r["accountUuid"] = a["uuid"]
        r["emailAddress"] = a["email"] ?? a["email_address"]
        r["organizationUuid"] = o["uuid"]
        r["displayName"] = a["display_name"]
        r["fullName"] = a["full_name"]
        r["accountCreatedAt"] = a["created_at"]
        r["organizationName"] = o["name"]
        r["organizationType"] = o["organization_type"]
        r["organizationRateLimitTier"] = o["rate_limit_tier"]
        r["hasExtraUsageEnabled"] = o["has_extra_usage_enabled"] ?? false
        r["billingType"] = o["billing_type"]
        r["subscriptionCreatedAt"] = o["subscription_created_at"]
        r["ccOnboardingFlags"] = o["cc_onboarding_flags"] ?? [String: Any]()
        r["claudeCodeTrialEndsAt"] = o["claude_code_trial_ends_at"] ?? NSNull()
        r["claudeCodeTrialDurationDays"] = o["claude_code_trial_duration_days"] ?? NSNull()
        r["seatTier"] = o["seat_tier"] ?? NSNull()
        r["profileFetchedAt"] = Stamp.ms(Date())
        return r
    }

    static func write(_ p: [String: Any], expecting access: String?) throws {
        let data = try JSONSerialization.data(withJSONObject: p, options: [.withoutEscapingSlashes])
        let hex = data.map { String(format: "%02x", $0) }.joined()
        let line = "add-generic-password -U -a \"\(user)\" -s \"\(Paths.keychainService)\" -X \"\(hex)\"\n"
        let r = line.utf8.count <= 4032
            ? Shell.exec("/usr/bin/security", ["-i"], stdin: line)
            : Shell.exec("/usr/bin/security", ["add-generic-password", "-U", "-a", user, "-s", Paths.keychainService, "-X", hex])
        guard r.status == 0 else { throw ProviderError.other("Keychain write failed: \(r.err)") }
        if let access, (payload()?["claudeAiOauth"] as? [String: Any])?["accessToken"] as? String != access {
            throw ProviderError.other("Keychain write didn't stick")
        }
    }

    struct RefreshLock {
        let url = Paths.claudeDir.appendingPathComponent(".oauth_refresh.lock")
        private(set) var mine = false

        init() throws {
            let deadline = Date().addingTimeInterval(15)
            while true {
                if mkdir(url.path, 0o755) == 0 { mine = true; return }
                if errno == ENOENT { return }
                let m = (try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate]) as? Date
                if m.map({ Date().timeIntervalSince($0) > 60 }) ?? true { return }
                guard Date() < deadline else { throw ProviderError.other("Claude Code is refreshing its login, try again") }
                usleep(250_000)
            }
        }

        func release() { if mine { rmdir(url.path) } }
    }
}

enum CodexCLI {
    static var file: URL { Paths.codexHome.appendingPathComponent("auth.json") }

    static func read() -> Holding? {
        guard let t = Files.object(try? Data(contentsOf: file))?["tokens"] as? [String: Any],
              let at = t["access_token"] as? String else { return nil }
        let f = Family.codex(access: at, refresh: t["refresh_token"] as? String, idToken: t["id_token"] as? String,
                             accountId: t["account_id"] as? String)
        return Holding(tool: .codex, provider: .codex, family: f, account: f.key)
    }

    static func install(_ f: Family) throws -> [Holding] {
        let old = read()
        let data = try? Data(contentsOf: file)
        if let data { try Backup.save("codex-auth.json", data) }
        var o = Files.object(data) ?? [:]
        o["auth_mode"] = "chatgpt"
        if o["OPENAI_API_KEY"] == nil { o["OPENAI_API_KEY"] = NSNull() }
        o["tokens"] = tokens(f)
        o["last_refresh"] = Stamp.iso(Date())
        try Files.write(try Files.json(o), to: file)
        return old.map { [$0] } ?? []
    }

    static func tokens(_ f: Family) -> [String: Any] {
        var t: [String: Any] = ["access_token": f.access, "refresh_token": f.refresh ?? ""]
        if let v = f.idToken { t["id_token"] = v }
        if let v = f.accountId { t["account_id"] = v }
        return t
    }
}

enum Hermes {
    struct Home {
        var name: String
        var env: URL
        var data: Data
        var text: String

        var tokens: [String] { Hermes.tokens(text) }

        var vacated: Bool {
            let set = text.components(separatedBy: "\n").compactMap(assignment)
            return set.contains { $0.key == "ANTHROPIC_TOKEN" } && !set.contains { $0.key == "ANTHROPIC_API_KEY" && !$0.value.isEmpty }
        }
    }

    static func homes() -> [Home] {
        let root = Paths.hermesRoot
        let profiles = root.appendingPathComponent("profiles")
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: profiles.path)) ?? []).filter { !$0.hasPrefix(".") }.sorted()
        return ([("default", root)] + names.map { ($0, profiles.appendingPathComponent($0)) }).compactMap { name, dir in
            let env = dir.appendingPathComponent(".env")
            guard let data = try? Data(contentsOf: env), let text = String(data: data, encoding: .utf8) else { return nil }
            return Home(name: name, env: env, data: data, text: text)
        }
    }

    static func read(minted: [String: Minted]) -> [Holding] {
        homes().flatMap { h in h.tokens.map { holding($0, in: h.name, minted) } }
    }

    static func holding(_ token: String, in home: String, _ minted: [String: Minted]) -> Holding {
        let m = minted[Secret.fingerprint(token)]
        return Holding(tool: .hermes, provider: .claude, location: home,
                       family: Family(provider: .claude, access: token, expiresAt: m?.expiresAt), account: m?.account)
    }

    static func assignment(_ line: String) -> (prefix: String, key: String, quote: String, value: String)? {
        var s = Substring(line)
        if s.hasSuffix("\r") { s = s.dropLast() }
        var prefix = String(s.prefix { $0 == " " || $0 == "\t" })
        s = s.dropFirst(prefix.count)
        if s.hasPrefix("export ") { prefix += "export "; s = s.dropFirst(7) }
        guard let eq = s.firstIndex(of: "=") else { return nil }
        var v = s[s.index(after: eq)...].trimmingCharacters(in: .whitespaces)
        var quote = ""
        if v.count >= 2, let q = v.first, q == "\"" || q == "'", v.last == q { quote = String(q); v = String(v.dropFirst().dropLast()) }
        return (prefix, String(s[..<eq]), quote, v)
    }

    static func name(_ slot: Int) -> String { slot == 0 ? "ANTHROPIC_TOKEN" : "ANTHROPIC_TOKEN_\(slot + 1)" }

    static func slot(_ key: String) -> Int? {
        guard key.hasPrefix("ANTHROPIC_TOKEN") else { return nil }
        let i = key == name(0) ? 0 : (Int(key.dropFirst("ANTHROPIC_TOKEN_".count)) ?? 0) - 1
        return i >= 0 && name(i) == key ? i : nil
    }

    static func tokens(_ text: String) -> [String] {
        var found: [Int: String] = [:]
        for l in text.components(separatedBy: "\n").compactMap(assignment) where !l.value.isEmpty {
            if let i = slot(l.key), found[i] == nil { found[i] = l.value }
        }
        var out = found[0].map { [$0] } ?? []
        var i = 1
        while let t = found[i] { out.append(t); i += 1 }
        return out
    }

    static func rewrite(_ text: String, tokens: [String]) -> String {
        var lines = text.components(separatedBy: "\n")
        var missing = Set(tokens.indices)
        var last = lines.count - 1
        for i in lines.indices {
            guard let l = assignment(lines[i]), let s = slot(l.key) else { continue }
            let v = s < tokens.count ? tokens[s] : ""
            lines[i] = "\(l.prefix)\(l.key)=\(l.quote)\(v)\(l.quote)\(lines[i].hasSuffix("\r") ? "\r" : "")"
            missing.remove(s)
            last = i
        }
        let cr = lines[last].hasSuffix("\r") ? "\r" : ""
        lines.insert(contentsOf: missing.sorted().map { "\(name($0))=\(tokens[$0])\(cr)" }, at: last + 1)
        return lines.joined(separator: "\n")
    }

    static func edit(_ change: ([Home]) throws -> [(home: Home, tokens: [String])]) throws {
        let locks = try homes().map { try FileLock($0.env.resolvingSymlinksInPath().appendingPathExtension("lock"), timeout: 10) }
        defer { locks.forEach { $0.release() } }
        let edits = try change(homes()).filter { $0.tokens != $0.home.tokens }
        for e in edits { try Backup.save("hermes-\(e.home.name)-env", e.home.data) }
        var done: [Home] = []
        do {
            for e in edits {
                try Files.write(Data(rewrite(e.home.text, tokens: e.tokens).utf8), to: e.home.env)
                done.append(e.home)
            }
        } catch {
            for h in done.reversed() { try? Files.write(h.data, to: h.env) }
            throw error
        }
    }

    static func install(_ f: Family, for account: String, minted: [String: Minted]) throws {
        try edit { homes in
            var into = homes.filter { !$0.tokens.isEmpty }
            if into.isEmpty { into = homes.filter(\.vacated) }
            guard !into.isEmpty else { throw ProviderError.other("no Hermes home sets ANTHROPIC_TOKEN") }
            return into.map { h in
                let mine = { (t: String) in minted[Secret.fingerprint(t)]?.account == account }
                var t = h.tokens
                let at = t.firstIndex(where: mine) ?? t.count
                t.removeAll(where: mine)
                t.insert(f.access, at: at)
                return (h, t)
            }
        }
    }

    static func remove(_ account: String, minted: [String: Minted]) throws -> [Holding] {
        var out: [Holding] = []
        try edit { homes in
            homes.map { h in
                let held = h.tokens.map { holding($0, in: h.name, minted) }
                out += held.filter { $0.account == account }
                return (h, held.filter { $0.account != account }.map(\.family.access))
            }
        }
        return out
    }
}

enum OMP {
    static func provider(_ p: Provider) -> String { p == .claude ? "anthropic" : "openai-codex" }

    static func query(_ sql: String) -> [[String: Any]]? {
        guard FileManager.default.fileExists(atPath: Paths.ompDB.path) else { return nil }
        let r = Shell.exec("/usr/bin/sqlite3", ["-cmd", ".timeout 2000", "-json", Paths.ompDB.path, sql])
        guard r.status == 0 else { return nil }
        if r.out.isEmpty { return [] }
        return (try? JSONSerialization.jsonObject(with: Data(r.out.utf8))) as? [[String: Any]]
    }

    static func read() -> [Holding] {
        let rows = query("SELECT id, provider, data, disabled_cause FROM auth_credentials WHERE provider IN ('anthropic', 'openai-codex') ORDER BY id") ?? []
        return rows.compactMap(holding)
    }

    static func holding(_ row: [String: Any]) -> Holding? {
        guard let p = Provider.allCases.first(where: { $0 != .openrouter && provider($0) == row["provider"] as? String }),
              let d = Files.object((row["data"] as? String).map { Data($0.utf8) }), let at = d["access"] as? String else { return nil }
        var f = p == .codex
            ? Family.codex(access: at, refresh: d["refresh"] as? String, idToken: nil, accountId: d["accountId"] as? String)
            : Family(provider: .claude, access: at, refresh: d["refresh"] as? String, accountId: d["accountId"] as? String)
        f.expiresAt = (d["expires"] as? Double).map { Date(timeIntervalSince1970: $0 / 1000) }
        f.email = d["email"] as? String ?? f.email
        f.orgId = d["orgId"] as? String
        f.orgName = d["orgName"] as? String
        let id = (row["id"] as? NSNumber)?.intValue ?? 0
        return Holding(tool: .omp, provider: p, location: "row \(id)", family: f,
                       dead: row["disabled_cause"] as? String, account: f.key)
    }

    static func install(_ f: Family) throws -> [Holding] {
        let pid = quoted(provider(f.provider))
        let org = f.provider == .codex ? f.accountId : f.orgId
        var data: [String: Any] = ["access": f.access, "refresh": f.refresh ?? "", "expires": Stamp.ms(f.expiresAt),
                                   "authorizedAt": Stamp.ms(Date())]
        data["email"] = f.email
        data["accountId"] = f.accountId
        data["orgId"] = org
        data["orgName"] = f.orgName
        let email = f.email.map { "email:\($0.trimmingCharacters(in: .whitespaces).lowercased())" }
        let identity = [email, org.map { "org:\($0)" }].compactMap { $0 }.joined(separator: "|")
        let json = String(data: try JSONSerialization.data(withJSONObject: data, options: [.sortedKeys, .withoutEscapingSlashes]), encoding: .utf8)!
        return try replace(f.key, with: """
        UPDATE auth_credentials SET disabled_cause = 'replaced by oauth login' WHERE provider = \(pid) AND credential_type = 'api_key' AND disabled_cause IS NULL;
        INSERT INTO auth_credentials (provider, credential_type, data, identity_key) VALUES (\(pid), 'oauth', \(quoted(json)), \(identity.isEmpty ? "NULL" : quoted(identity)));
        """)
    }

    static func remove(_ account: String) throws -> [Holding] { try replace(account, with: "") }

    static func quoted(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "''") + "'" }

    private static func replace(_ account: String?, with insert: String) throws -> [Holding] {
        guard let all = query("SELECT * FROM auth_credentials") else { throw ProviderError.other("can't read \(Paths.ompDB.path)") }
        let ids = all.filter { r in account != nil && holding(r)?.account == account }
            .compactMap { ($0["id"] as? NSNumber)?.stringValue }.joined(separator: ", ")
        if ids.isEmpty, insert.isEmpty { return [] }
        try Backup.save("omp-auth_credentials", try Files.json(all))

        for _ in 0..<40 {
            let sql = """
            .bail on
            .timeout 5000
            .mode json
            BEGIN IMMEDIATE;
            CREATE TEMP TABLE brim_lease_check (leased INTEGER CHECK (leased = 0));
            INSERT INTO brim_lease_check SELECT count(*) FROM auth_credential_refresh_leases WHERE expires_at_ms > \(Stamp.ms(Date())) AND credential_id IN (\(ids));
            SELECT id, provider, data, disabled_cause FROM auth_credentials WHERE id IN (\(ids)) ORDER BY id;
            DELETE FROM auth_credentials WHERE id IN (\(ids));
            \(insert)
            COMMIT;
            """
            let r = Shell.exec("/usr/bin/sqlite3", [Paths.ompDB.path], stdin: sql)
            if r.status == 0 {
                let rows = r.out.isEmpty ? [] : ((try? JSONSerialization.jsonObject(with: Data(r.out.utf8))) as? [[String: Any]] ?? [])
                return rows.compactMap(holding)
            }
            guard r.err.contains("CHECK constraint failed") else { throw ProviderError.other("OMP write failed: \(r.err)") }
            usleep(500_000)
        }
        throw ProviderError.other("OMP is refreshing its login, try again")
    }
}

enum Tools {
    static func scan(minted: [String: Minted]) -> [Holding] {
        var out: [Holding] = []
        if let h = ClaudeCode.read() { out.append(h) }
        if let h = CodexCLI.read() { out.append(h) }
        out += Hermes.read(minted: minted)
        out += OMP.read()
        return out
    }

    static func read(_ t: Tool, _ p: Provider, minted: [String: Minted]) -> [Holding] {
        switch t {
        case .claudeCode: return ClaudeCode.read().map { [$0] } ?? []
        case .codex: return CodexCLI.read().map { [$0] } ?? []
        case .hermes: return Hermes.read(minted: minted)
        case .omp: return OMP.read().filter { $0.provider == p }
        }
    }

    static func install(_ t: Tool, _ f: Family, for account: String, profile: [String: Any]?, minted: [String: Minted]) throws -> [Holding] {
        switch t {
        case .claudeCode: return try ClaudeCode.install(f, profile: profile ?? [:])
        case .codex: return try CodexCLI.install(f)
        case .hermes: try Hermes.install(f, for: account, minted: minted); return []
        case .omp: return try OMP.install(f)
        }
    }

    static func remove(_ t: Tool, _ account: String, minted: [String: Minted]) throws -> [Holding] {
        switch t {
        case .claudeCode, .codex: throw ProviderError.other("\(t.name) holds one account; switch it to another instead")
        case .hermes: return try Hermes.remove(account, minted: minted)
        case .omp: return try OMP.remove(account)
        }
    }
}

enum JSONText {
    static func replacing(_ key: String, in data: Data, with value: [String: Any]) throws -> Data {
        let b = [UInt8](data)
        let bad = ProviderError.other("unexpected JSON")
        var i = 0
        func isSpace(_ c: UInt8) -> Bool { c == 0x20 || c == 0x09 || c == 0x0a || c == 0x0d }
        func ws() { while i < b.count, isSpace(b[i]) { i += 1 } }
        func string() throws {
            i += 1
            while i < b.count {
                if b[i] == 0x5c { i += 2; continue }
                i += 1
                if b[i - 1] == 0x22 { return }
            }
            throw bad
        }
        func skipValue() throws {
            guard i < b.count else { throw bad }
            switch b[i] {
            case 0x22: try string()
            case 0x7b, 0x5b:
                var depth = 0
                while i < b.count {
                    if b[i] == 0x22 { try string(); continue }
                    if b[i] == 0x7b || b[i] == 0x5b { depth += 1 }
                    if b[i] == 0x7d || b[i] == 0x5d { depth -= 1; if depth == 0 { i += 1; return } }
                    i += 1
                }
                throw bad
            default:
                while i < b.count, b[i] != 0x2c, b[i] != 0x7d, !isSpace(b[i]) { i += 1 }
            }
        }
        var rendered = try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        rendered = Data(String(decoding: rendered, as: UTF8.self).replacingOccurrences(of: "\n", with: "\n  ").utf8)

        ws()
        guard i < b.count, b[i] == 0x7b else { throw bad }
        let open = i
        i += 1
        var out: Data?
        while out == nil {
            ws()
            if i < b.count, b[i] == 0x7d { break }
            guard i < b.count, b[i] == 0x22 else { throw bad }
            let k0 = i
            try string()
            let name = try JSONSerialization.jsonObject(with: Data(b[k0..<i]), options: .fragmentsAllowed) as? String
            ws()
            guard i < b.count, b[i] == 0x3a else { throw bad }
            i += 1
            ws()
            let v0 = i
            try skipValue()
            if name == key { out = Data(b[..<v0]) + rendered + Data(b[i...]); break }
            ws()
            guard i < b.count, b[i] == 0x2c else { break }
            i += 1
        }
        if out == nil {
            var j = open + 1
            while j < b.count, isSpace(b[j]) { j += 1 }
            let empty = j < b.count && b[j] == 0x7d
            out = Data(b[...open]) + Data("\n  \"\(key)\": ".utf8) + rendered + Data((empty ? "\n" : ",").utf8) + Data(b[(open + 1)...])
        }
        guard let result = out, let check = Files.object(result), check[key] != nil else { throw bad }
        return result
    }
}
