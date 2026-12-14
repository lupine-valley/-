import Foundation

enum ProfileSearch {
    static func normalize(_ text: String) -> String {
        let aliases = ["mts": "mts", "megafon": "megafon", "beeline": "beeline", "vimpelcom": "vimpelcom",
                       "t2": "t2", "tele2": "t2", "yota": "yota"]
        return text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "ru_RU"))
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
            .map { aliases[$0] ?? $0 }.joined(separator: " ")
    }
    static func matches(_ profile: CarrierProfile, query: String, research: ProfileResearch) -> Bool {
        let words = normalize(query).split(separator: " ")
        guard !words.isEmpty else { return true }
        let rules = research.rules(for: profile).filter(\.candidate)
        let operatorIDs = Set(rules.flatMap(\.operators))
        let aliases: [String: String] = ["mts": "mts", "megafon": "megafon", "beeline": "beeline",
            "t2": "t2 tele2", "yota": "yota", "other": "mvno"]
        let countries = ["ro": "罗马尼亚 Romania", "hu": "匈牙利 Hungary", "dk": "丹麦 Denmark", "ua": "乌克兰 Ukraine",
                         "az": "阿塞拜疆 Azerbaijan", "ru": "俄罗斯 Russia", "tr": "土耳其 Turkey", "is": "冰岛 Iceland"]
        let region = profile.identifier.split(separator: "_").last.map(String.init) ?? ""
        let operatorText = operatorIDs.compactMap { aliases[$0] }.joined(separator: " ")
        let haystack = normalize([profile.name, profile.identifier, profile.version, operatorText, countries[region] ?? ""].joined(separator: " "))
        return words.allSatisfy { haystack.contains($0) }
    }
}
