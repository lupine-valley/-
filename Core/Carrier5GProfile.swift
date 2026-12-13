import Foundation

/// The 5G related keys that show up in real iPhone carrier bundles, plus a parser for
/// hand-written overrides.
///
/// Nothing here is invented: every key below is one that appears in shipping
/// `carrier.plist` files across operator bundles. They are not universal though — an
/// operator that never shipped 5G has no `Show5G` key at all. The store therefore offers
/// a "only touch keys that already exist" mode, which is the safe way to switch a bundle.
enum Carrier5GProfile {

    struct KeySpec: Identifiable, Hashable {
        let key: String
        let title: String
        let detail: String
        let kind: Kind

        var id: String { key }

        enum Kind: Hashable {
            case flag
            case number
            case text
        }
    }

    static let candidates: [KeySpec] = [
        KeySpec(key: "Show5G", title: "显示 5G",
                detail: "运营商包里控制 5G 指示与开关是否出现的键。", kind: .flag),
        KeySpec(key: "Show5GPlus", title: "显示 5G+",
                detail: "5G+ / 5G-A 的指示位。部分运营商包才有。", kind: .flag),
        KeySpec(key: "Enable5G", title: "启用 5G",
                detail: "能力位，决定这一条线路是否可以协商 NR。", kind: .flag),
        KeySpec(key: "Supports5GNSA", title: "5G NSA",
                detail: "非独立组网，锚在 LTE 上，绝大多数现网走这条。", kind: .flag),
        KeySpec(key: "Supports5GSA", title: "5G SA",
                detail: "独立组网，需要运营商核心网支持。", kind: .flag),
        KeySpec(key: "5GStandaloneAllowed", title: "允许 SA 待机",
                detail: "部分包用这个键控制 SA 待机策略。", kind: .flag),
    ]

    struct Issue: Identifiable, Hashable {
        let id = UUID()
        let line: String
        let message: String
    }

    /// Parses lines of `Key = value`. Booleans accept true/false/1/0/yes/no, integers are
    /// detected by a leading digit, everything else is a string. Keys are written verbatim.
    static func parseOverrides(_ text: String) -> (values: [String: Any], issues: [Issue]) {
        var values: [String: Any] = [:]
        var issues: [Issue] = []
        let lines = text.split(whereSeparator: { $0 == "\n" || $0 == ";" })
        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            let parts = line.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else {
                issues.append(Issue(line: line, message: "缺少等号"))
                continue
            }
            let key = parts[0].trimmingCharacters(in: .whitespaces)
            let raw = parts[1].trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty else {
                issues.append(Issue(line: line, message: "键名为空"))
                continue
            }
            values[key] = typed(raw)
        }
        return (values, issues)
    }

    static func typed(_ raw: String) -> Any {
        switch raw.lowercased() {
        case "true", "yes", "1": return true
        case "false", "no", "0": return false
        default: break
        }
        if let value = Int(raw) { return value }
        if let value = Double(raw) { return value }
        let unquoted = raw.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        return unquoted
    }

    /// The preset plan: every candidate set to `true`. Callers filter it down to the keys
    /// the target bundle actually contains before handing it to the store.
    static var presetFlags: [String: Any] {
        Dictionary(uniqueKeysWithValues: candidates.map { ($0.key, true as Any) })
    }

    static func existingKeys(in settings: [String: Any]) -> [KeySpec] {
        candidates.filter { settings[$0.key] != nil }
    }

    static func missingKeys(in settings: [String: Any]) -> [KeySpec] {
        candidates.filter { settings[$0.key] == nil }
    }
}
