import Foundation

/// Interface languages. The English text is the key: `tr("Save")` returns the
/// Ukrainian for it when Ukrainian is on, and the English itself otherwise.
///
/// What is stored on disk stays canonical: tags, distortion names, score bands
/// and dialog kinds are written in English and translated only when shown, so
/// switching language never splits the history in two.
public enum Lang: String, Sendable, CaseIterable, Identifiable {
    case en, uk

    public var id: String { rawValue }
    public var endonym: String { self == .en ? "English" : "Українська" }
    public var englishName: String { self == .en ? "English" : "Ukrainian" }
}

public enum L10n {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var stored: Lang = .en

    /// Set while building text for the model, which always reads English labels.
    @TaskLocal public static var forced: Lang?

    /// The interface language of the running app.
    public static var current: Lang {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }

    public static var lang: Lang { forced ?? current }

    /// Runs `body` with every `tr` returning English.
    public static func english<T>(_ body: () throws -> T) rethrows -> T {
        try $forced.withValue(.en, operation: body)
    }

    public static func using<T>(_ lang: Lang, _ body: () throws -> T) rethrows -> T {
        try $forced.withValue(lang, operation: body)
    }

    /// `setting` is "en", "uk" or "system" (the first of the Mac's preferred
    /// languages that Buoy has).
    public static func resolve(_ setting: String, preferred: [String] = Locale.preferredLanguages) -> Lang {
        if let chosen = Lang(rawValue: setting) { return chosen }
        for code in preferred {
            if let match = Lang.allCases.first(where: { code == $0.rawValue || code.hasPrefix($0.rawValue + "-") }) { return match }
        }
        return .en
    }

    /// For dates and numbers: the Mac's own region when it speaks the
    /// interface language, a plain one otherwise.
    public static var locale: Locale {
        let system = Locale.current
        if system.language.languageCode?.identifier == lang.rawValue { return system }
        return Locale(identifier: lang == .uk ? "uk_UA" : "en_GB")
    }

    static func lookup(_ key: String) -> String {
        lang == .uk ? (Ukrainian.table[key] ?? key) : key
    }

    /// Fills `%@` (in order) and `%1$@`, `%2$@` (by position) in one pass, so
    /// an argument that itself contains a marker is left alone.
    static func fill(_ format: String, _ args: [String]) -> String {
        guard !args.isEmpty else { return format }
        var out = ""
        var next = 0
        var rest = Substring(format)
        while let percent = rest.firstIndex(of: "%") {
            out += rest[..<percent]
            let after = rest[rest.index(after: percent)...]
            if after.hasPrefix("@") {
                out += next < args.count ? args[next] : "%@"
                next += 1
                rest = after.dropFirst()
            } else if let digit = after.first?.wholeNumberValue, after.dropFirst().hasPrefix("$@") {
                out += (1...args.count).contains(digit) ? args[digit - 1] : ""
                rest = after.dropFirst(3)
            } else {
                out += "%"
                rest = after
            }
        }
        return out + rest
    }

    /// Ukrainian picks among three forms: 1 день, 2 дні, 5 днів.
    static func ukrainianForm(_ n: Int) -> Int {
        let (ones, tens) = (abs(n) % 10, abs(n) % 100)
        if ones == 1, tens != 11 { return 0 }
        if (2...4).contains(ones), !(12...14).contains(tens) { return 1 }
        return 2
    }
}

/// The text for `english` in the interface language.
public func tr(_ english: String) -> String {
    L10n.lookup(english)
}

/// The same with arguments, written `%@` in the key.
public func tr(_ english: String, _ args: String...) -> String {
    L10n.fill(L10n.lookup(english), args)
}

/// The right word form for a count: `plural(3, "day", "days")`. The number is
/// not included.
public func plural(_ n: Int, _ one: String, _ other: String) -> String {
    if L10n.lang == .uk, let forms = Ukrainian.plurals[one + "|" + other] {
        return forms[L10n.ukrainianForm(n)]
    }
    return n == 1 ? one : other
}
