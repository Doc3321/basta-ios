import Foundation

// Pure rules of the team invite: "הדבקה מרשימה" (lines like "ראובן כהן 0521234567" or CSV),
// local checks before the server's, what a checked row shows (✓ / ⚠ and the problem), which
// actions an invite allows, and the stable colour of a worker's avatar.

/// One person read from a pasted list. `phone` is digits (and a leading +) only, empty when the
/// line had none; the server validates it.
public struct TeamPastePerson: Sendable, Hashable {
    public let name: String
    public let phone: String

    public init(name: String, phone: String) {
        self.name = name
        self.phone = phone
    }
}

public enum TeamPaste {
    /// Direction marks WhatsApp and Contacts put around names and numbers.
    private static let invisible: Set<Character> = [
        "\u{200E}", "\u{200F}", "\u{202A}", "\u{202B}", "\u{202C}", "\u{202D}", "\u{202E}",
        "\u{2066}", "\u{2067}", "\u{2068}", "\u{2069}", "\u{FEFF}", "\u{00A0}",
    ]
    /// Characters a written phone number may contain between its digits.
    private static let phoneChars = Set("0123456789+-(). ")
    /// Header words of a CSV export ("name,phone", "שם,טלפון").
    private static let headerWords: Set<String> = [
        "name", "names", "full name", "phone", "mobile", "tel", "telephone", "number",
        "שם", "שם מלא", "טלפון", "נייד", "מספר", "פלאפון", "שם פרטי", "שם משפחה",
    ]

    /// Every person in the text, in order: one per line; a line with a comma, semicolon or tab
    /// is CSV (the phone is the field with nine or more digits, the other fields make the name).
    /// Empty lines and a header row are skipped; a line with a name but no phone keeps the name.
    public static func parse(_ text: String) -> [TeamPastePerson] {
        var out: [TeamPastePerson] = []
        let lines = text.split(whereSeparator: { $0 == "\n" || $0 == "\r" || $0 == "\r\n" || $0 == "\u{2028}" })
        for raw in lines {
            let line = String(raw.map { invisible.contains($0) ? " " : $0 }).trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if let person = isCSV(line) ? csvLine(line) : plainLine(line) {
                out.append(person)
            }
        }
        return out
    }

    static func isCSV(_ line: String) -> Bool {
        line.contains(",") || line.contains(";") || line.contains("\t")
    }

    static func csvLine(_ line: String) -> TeamPastePerson? {
        let fields = line.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "," || $0 == ";" || $0 == "\t" })
            .map { $0.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\"'")) }
            .map { $0.trimmingCharacters(in: .whitespaces) }
        var phone = ""
        var names: [String] = []
        for field in fields where !field.isEmpty {
            if phone.isEmpty, looksLikePhone(field) {
                phone = digits(field)
            } else if !looksLikePhone(field) {
                names.append(field)
            }
        }
        if phone.isEmpty, isHeader(fields) { return nil }
        let name = clean(names.joined(separator: " "))
        if name.isEmpty && phone.isEmpty { return nil }
        return TeamPastePerson(name: name, phone: phone)
    }

    static func plainLine(_ line: String) -> TeamPastePerson? {
        // The longest run of phone characters holding nine or more digits is the number.
        var best: Range<String.Index>?
        var bestDigits = 0
        var i = line.startIndex
        while i < line.endIndex {
            guard line[i].isASCII, line[i].isNumber || line[i] == "+" || line[i] == "(" else {
                i = line.index(after: i)
                continue
            }
            var j = i
            var end = i
            var count = 0
            while j < line.endIndex, phoneChars.contains(line[j]) {
                if line[j].isNumber { count += 1; end = line.index(after: j) }
                j = line.index(after: j)
            }
            if count >= 9, count > bestDigits {
                best = i..<end
                bestDigits = count
            }
            i = j > i ? j : line.index(after: i)
        }
        if let best {
            let phone = digits(String(line[best]))
            var rest = line
            rest.replaceSubrange(best, with: " ")
            return TeamPastePerson(name: clean(rest), phone: phone)
        }
        if isHeader([line]) { return nil }
        let name = clean(line)
        return name.isEmpty ? nil : TeamPastePerson(name: name, phone: "")
    }

    /// Nine or more digits and nothing but phone characters.
    static func looksLikePhone(_ field: String) -> Bool {
        let digitCount = field.filter { $0.isASCII && $0.isNumber }.count
        return digitCount >= 9 && field.allSatisfy { phoneChars.contains($0) }
    }

    /// Digits, with the leading + kept ("+972 52-123-4567" → "+972521234567").
    static func digits(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        let d = trimmed.filter { $0.isASCII && $0.isNumber }
        return trimmed.hasPrefix("+") ? "+" + d : d
    }

    static func isHeader(_ fields: [String]) -> Bool {
        let words = fields.map { $0.lowercased().trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return !words.isEmpty && words.allSatisfy { headerWords.contains($0) }
    }

    /// The name without the separators around a removed number ("ראובן - " → "ראובן"), one
    /// space between words, a list number ("1." / "2)") dropped.
    static func clean(_ raw: String) -> String {
        var words = raw.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        let junk = CharacterSet(charactersIn: "-–—:|•·*,;")
        words = words.map { $0.trimmingCharacters(in: junk) }.filter { !$0.isEmpty }
        if let first = words.first, first.count <= 3,
           first.dropLast().allSatisfy({ $0.isASCII && $0.isNumber }),
           first.last == "." || first.last == ")",
           first.count > 1 {
            words.removeFirst()
        }
        return words.joined(separator: " ")
    }
}

/// What a problem slug on a checked row (or a refused create) means.
public enum TeamInviteProblem: String, CaseIterable, Sendable, Hashable {
    case phoneInvalid = "phone-invalid"
    case phoneDuplicate = "phone-duplicate"
    case phoneOwner = "phone-owner"
    case loginLinked = "login-linked"
    case nameRequired = "name-required"
    case branchNotAllowed = "branch-not-allowed"
    case planLimit = "plan-limit"
}

/// ✓ or ⚠ beside a row once the server checked the list.
public enum TeamRowMark: Sendable, Hashable {
    /// Will be invited (a new worker, or an existing one linked).
    case ok
    /// Needs a fix before the link can be made.
    case warning
}

public enum TeamInviteRules {
    /// The most people one link may carry (the server says the same).
    public static let maxPeople = 50
    /// The expiry choices, in days; a week by default.
    public static let expiryDays = [1, 3, 7, 14, 30]
    public static let defaultExpiryDays = 7

    /// The row's mark from the server's status (unknown statuses ask for a look).
    public static func mark(_ status: BatchCheckRowStatus) -> TeamRowMark {
        switch status {
        case .new, .existing: .ok
        case .error, .unknown: .warning
        }
    }

    /// A row's mark: a problem always wins over the status.
    public static func mark(_ row: BatchCheckRowOut) -> TeamRowMark {
        if let problem = row.problem, !problem.isEmpty { return .warning }
        return mark(row.status)
    }

    public static func problem(_ slug: String?) -> TeamInviteProblem? {
        slug.flatMap { TeamInviteProblem(rawValue: $0) }
    }

    /// What the app can say before asking the server: a name, and a phone with nine digits.
    /// The server's check decides the rest (owner's phone, duplicates, plan limit, stands).
    public static func localProblem(name: String, phone: String) -> TeamInviteProblem? {
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .nameRequired }
        if TeamPaste.digits(phone).filter(\.isNumber).count < 9 { return .phoneInvalid }
        return nil
    }

    /// A row that holds nothing (left out of the list sent).
    public static func isBlank(name: String, phone: String) -> Bool {
        name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && phone.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Uses default to the list's size; the owner may lower or raise it (1–50).
    public static func clampUses(_ uses: Int) -> Int { min(max(uses, 1), maxPeople) }

    /// "קישור חדש": only for an invite that still takes people.
    public static func canRenewLink(_ invite: BatchInviteOut) -> Bool { invite.status == .active }

    /// Revoke: while the link is active or full (people may still be waiting).
    public static func canRevoke(_ invite: BatchInviteOut) -> Bool {
        invite.status == .active || invite.status == .full
    }

    public static func joined(_ invite: BatchInviteOut) -> Int {
        invite.people.filter { $0.status == .joined }.count
    }

    /// The invite's badge: active in blue, the rest neutral (never green / red: nothing is wrong).
    public static func tone(_ status: BatchInviteStatus) -> Tone {
        switch status {
        case .active: .info
        case .full, .expired, .revoked, .unknown: .neutral
        }
    }

    /// A person's badge: joined is done (success), waiting is neutral.
    public static func tone(_ status: BatchPersonStatus) -> Tone {
        switch status {
        case .joined: .success
        case .pending, .unknown: .neutral
        }
    }

    /// Active first, then the newest expiry.
    public static func ordered(_ invites: [BatchInviteOut]) -> [BatchInviteOut] {
        invites.sorted { a, b in
            let aa = a.status == .active, ba = b.status == .active
            if aa != ba { return aa }
            return a.expiresAt > b.expiresAt
        }
    }
}

// MARK: avatar colours

/// The web's accent tints (`components/control/tints.ts::TINTS`, in its order; the app maps each
/// to the same `tint-*` tokens). Never the stock-status colours, never red.
public enum AccentHue: Int, CaseIterable, Sendable, Hashable {
    /// Growth, sales and money.
    case meadow
    /// People, stands and information.
    case sky
    /// The forecast, highlights and cash.
    case sun
    /// Products and flowers.
    case rose
    /// Transfers, roles and settings.
    case lilac
}

public enum AccentHash {
    /// FNV-1a over the bytes: stable across launches and devices (Swift's `hashValue` isn't).
    public static func fnv1a<S: Sequence>(_ bytes: S) -> UInt64 where S.Element == UInt8 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in bytes {
            hash ^= UInt64(b)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return hash
    }

    public static func index(for key: String, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return Int(fnv1a(Array(key.lowercased().utf8)) % UInt64(count))
    }

    /// The same worker always gets the same colour (the id's lowercase text, as the API sends it).
    public static func hue(for id: UUID) -> AccentHue {
        hue(for: id.uuidString)
    }

    /// The web's `personTint`: the same person has the same colour on both.
    public static func hue(for key: String) -> AccentHue {
        let all = AccentHue.allCases
        var h: UInt32 = 0
        for unit in key.lowercased().utf16 { h = h &* 31 &+ UInt32(unit) }
        return all[Int(h % UInt32(all.count))]
    }
}
