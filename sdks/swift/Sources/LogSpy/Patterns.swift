import Foundation

/// A kind of secret LOGSPY finds by its shape in any text.
public enum LogSpyPattern: String, Sendable, CaseIterable {
    /// JSON web tokens, signed or not.
    case jwt
    /// The credential after `Bearer` or `Basic`.
    case authScheme = "auth_scheme"
    /// The value in `name=value`, `name: value` or `"name":"value"`, where the
    /// name is one of the secret names.
    case namedValue = "named_value"
    /// The password in `scheme://user:password@host`.
    case urlUserinfo = "url_userinfo"
    /// Payment card numbers, checked with the Luhn sum.
    case card
    /// Phone numbers: `+` and 9 to 15 digits, and Iranian `09` numbers. Off by
    /// default.
    case phone
    /// Iranian national ids with a valid check digit. Off by default.
    case iranNationalId = "iran_national_id"
}

// A port of packages/logspy/lib/src/rules/patterns.dart. Both are tested with
// packages/logspy/test/format/vectors.json. The text is read as UTF-16 units,
// as in Dart, and once for each pattern.
enum SecretPatterns {
    typealias Units = [UInt16]

    static let redacted = Units("<redacted>".utf16)
    private static let redactedInURL = Units("%3Credacted%3E".utf16)

    /// `text` with what `patterns` find replaced. `names` are normalized secret
    /// names. A `data:` URL is left as it is.
    static func apply(_ text: String, patterns: Set<LogSpyPattern>, names: Set<String>) -> String {
        if text.isEmpty || patterns.isEmpty || text.hasPrefix("data:") { return text }
        guard text.contains(";base64,") else {
            return applyAll(text, patterns: patterns, names: names)
        }
        let whole = text as NSString
        var out = ""
        var from = 0
        for match in dataURL.matches(in: text, range: NSRange(location: 0, length: whole.length)) {
            let before = NSRange(location: from, length: match.range.location - from)
            out += applyAll(whole.substring(with: before), patterns: patterns, names: names)
            out += whole.substring(with: match.range)
            from = NSMaxRange(match.range)
        }
        return out + applyAll(whole.substring(from: from), patterns: patterns, names: names)
    }

    private static let dataURL = regex(#"data:[\w/+.-]{0,100};base64,[A-Za-z0-9+/=]*"#)
    private static let scheme = regex(#"(bearer|basic)( +)([A-Za-z0-9._~+/=-]+)"#, ignoringCase: true)
    private static let userInfo = regex(#"://([^:/?#\s@"'<>]*):[^/?#\s"']*@"#)

    private static func applyAll(
        _ text: String,
        patterns: Set<LogSpyPattern>,
        names: Set<String>
    ) -> String {
        var out = text
        if patterns.contains(.jwt), out.contains("eyJ") { out = hideJWT(Units(out.utf16)) ?? out }
        if patterns.contains(.authScheme) { out = hideAuthScheme(out) }
        if patterns.contains(.namedValue) { out = hideNamedValues(Units(out.utf16), names) ?? out }
        if patterns.contains(.urlUserinfo), out.contains("://") {
            out = replace(userInfo, in: out) { "://\($0[1]):<redacted>@" }
        }
        return hideNumbers(Units(out.utf16), patterns) ?? out
    }

    /// Also `auth.token`: the last part of a dotted name counts.
    static func isSecret(_ name: String, _ names: Set<String>) -> Bool {
        if names.contains(LogSpyRedactor.normalizeKey(name)) { return true }
        guard let dot = name.lastIndex(of: ".") else { return false }
        return names.contains(LogSpyRedactor.normalizeKey(String(name[name.index(after: dot)...])))
    }

    static func regex(_ pattern: String, ignoringCase: Bool = false) -> NSRegularExpression {
        // The patterns are constants, covered by the tests.
        // swiftlint:disable:next force_try
        try! NSRegularExpression(pattern: pattern, options: ignoringCase ? [.caseInsensitive] : [])
    }

    /// `text` with each match replaced by what `with` makes of its groups.
    static func replace(
        _ regex: NSRegularExpression,
        in text: String,
        with: ([String]) -> String
    ) -> String {
        let whole = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: whole.length))
        if matches.isEmpty { return text }
        var out = ""
        var from = 0
        for match in matches {
            out += whole.substring(with: NSRange(location: from, length: match.range.location - from))
            out += with((0..<match.numberOfRanges).map {
                let range = match.range(at: $0)
                return range.location == NSNotFound ? "" : whole.substring(with: range)
            })
            from = NSMaxRange(match.range)
        }
        return out + whole.substring(from: from)
    }

    // Splices replacements into a text; nil when there are none.
    private struct Edit {
        let text: Units
        private var out = Units()
        private var copied = 0

        init(_ text: Units) {
            self.text = text
        }

        mutating func replace(_ start: Int, _ end: Int) {
            out += text[copied..<start]
            out += redacted
            copied = end
        }

        var result: String? {
            copied == 0 ? nil : String(decoding: out + text[copied...], as: UTF16.self)
        }
    }

    private static func isBlank(_ c: UInt16) -> Bool { c == 0x20 || c == 0x09 }
    private static func isDigit(_ c: UInt16) -> Bool { c >= 0x30 && c <= 0x39 }
    private static func isLetter(_ c: UInt16) -> Bool { (c | 0x20) >= 0x61 && (c | 0x20) <= 0x7a }
    private static func isAlnum(_ c: UInt16) -> Bool { isDigit(c) || isLetter(c) }
    // A base64url character.
    private static func isToken(_ c: UInt16) -> Bool { isAlnum(c) || c == 0x5f || c == 0x2d }
    private static func isNameChar(_ c: UInt16) -> Bool { isToken(c) || c == 0x2e }

    private static func starts(_ s: Units, _ with: Units, at index: Int) -> Bool {
        index >= 0 && index + with.count <= s.count && s[index..<(index + with.count)].elementsEqual(with)
    }

    private static func tokenEnd(_ s: Units, _ from: Int) -> Int {
        var i = from
        while i < s.count, isToken(s[i]) { i += 1 }
        return i
    }

    private static func hideJWT(_ s: Units) -> String? {
        let head = Units("eyJ".utf16)
        let next = Units(".eyJ".utf16)
        var edit = Edit(s)
        var i = 0
        while i + 3 <= s.count {
            guard starts(s, head, at: i) else {
                i += 1
                continue
            }
            let start = i
            i = tokenEnd(s, start)
            guard starts(s, next, at: i) else { continue }
            var end = tokenEnd(s, i + 1)
            var more = 0
            // The signature, which may be empty, or the other parts of a JWE.
            while more < 3, end < s.count, s[end] == 0x2e {
                end = tokenEnd(s, end + 1)
                more += 1
            }
            guard more > 0 else { continue }
            edit.replace(start, end)
            i = end
        }
        return edit.result
    }

    private static func hideAuthScheme(_ s: String) -> String {
        replace(scheme, in: s) { groups in
            // A full stop ends the sentence, not the credential.
            var value = groups[3]
            while value.hasSuffix(".") { value.removeLast() }
            guard value.utf16.count >= 8 else { return groups[0] }
            let units = Units(value.utf16)
            let rest = units.dropFirst()
            // Prose such as `Bearer authentication failed` stays.
            let isSecret = units.contains { !isLetter($0) }
                || rest.contains { $0 >= 0x41 && $0 <= 0x5a } && rest.contains { $0 >= 0x61 && $0 <= 0x7a }
            guard isSecret else { return groups[0] }
            return "\(groups[1])\(groups[2])<redacted>\(groups[3].dropFirst(value.count))"
        }
    }

    // What ends a value without quotes: space, `,` `;` `&` `}` `]` `)`.
    private static func endsBare(_ c: UInt16) -> Bool {
        c == 0x20 || (c >= 0x09 && c <= 0x0d)
            || [0x2c, 0x3b, 0x26, 0x7d, 0x5d, 0x29].contains(c)
    }

    // Their value is the whole line.
    private static let wholeLine: Set<String> = [
        "authorization", "proxyauthorization", "cookie", "setcookie",
    ]
    private static let kept: Set<String> = ["null", "true", "false"]

    private static func hideNamedValues(_ s: Units, _ names: Set<String>) -> String? {
        let colon: UInt16 = 0x3a, equals: UInt16 = 0x3d, backslash: UInt16 = 0x5c
        let slashes = Units("//".utf16)
        var edit = Edit(s)
        let length = s.count
        var i = -1
        while i + 1 < length {
            i += 1
            let separator = s[i]
            guard separator == colon || separator == equals else { continue }
            // The scheme of a URL.
            if separator == colon, starts(s, slashes, at: i + 1) { continue }

            // The name, backwards: `name=`, `name :`, `"name":`, `\"name\":`.
            var j = i - 1
            while j >= 0, isBlank(s[j]) { j -= 1 }
            if j >= 0, s[j] == 0x22 || s[j] == 0x27 {
                j -= 1
                while j >= 0, s[j] == backslash { j -= 1 }
            }
            let nameEnd = j + 1
            while j >= 0, nameEnd - j <= 128, isNameChar(s[j]) { j -= 1 }
            let nameStart = j + 1
            guard nameStart < nameEnd else { continue }
            var name = String(decoding: s[nameStart..<nameEnd], as: UTF16.self)
            guard isSecret(name, names) else { continue }
            if let dot = name.lastIndex(of: ".") { name = String(name[name.index(after: dot)...]) }

            var start = i + 1
            while start < length, isBlank(s[start]) { start += 1 }
            var quote = start
            while quote < length, s[quote] == backslash { quote += 1 }
            if quote < length, s[quote] == 0x22 || s[quote] == 0x27 {
                let from = quote + 1
                let end = closingQuote(s, from, s[quote], escapes: quote - start)
                if end > from, !starts(s, redacted, at: from) {
                    edit.replace(from, end)
                    i = end - 1
                }
                continue
            }
            guard start < length else { continue }
            if starts(s, redacted, at: start) || starts(s, redactedInURL, at: start) { continue }

            var end = start
            // `?cookie=a&page=1` is a query, where the value ends at the `&`.
            let inQuery = separator == equals && nameStart > 0
                && (s[nameStart - 1] == 0x3f || s[nameStart - 1] == 0x26)
            if s[start] == 0x7b || s[start] == 0x5b {
                end = blockEnd(s, start)
                // Nothing in it.
                if end - start <= 2 { continue }
            } else if !inQuery, wholeLine.contains(LogSpyRedactor.normalizeKey(name)) {
                while end < length, s[end] != 0x0a, s[end] != 0x0d { end += 1 }
                while end > start, isBlank(s[end - 1]) { end -= 1 }
            } else {
                while end < length, !endsBare(s[end]) { end += 1 }
            }
            guard end > start else { continue }
            if end - start <= 5, kept.contains(String(decoding: s[start..<end], as: UTF16.self)) {
                continue
            }
            edit.replace(start, end)
            i = end - 1
        }
        return edit.result
    }

    // Where the quoted value that starts at `from` ends. With `escapes`
    // backslashes before its quote, as in JSON inside a string, it ends at a
    // quote with that many; a quote inside the value has more.
    private static func closingQuote(_ s: Units, _ from: Int, _ quote: UInt16, escapes: Int) -> Int {
        var slashes = 0
        var i = from
        while i < s.count {
            if s[i] == 0x5c {
                slashes += 1
            } else {
                if s[i] == quote, slashes % (2 * escapes + 2) == escapes { return i - escapes }
                slashes = 0
            }
            i += 1
        }
        return s.count
    }

    // The index after the `{…}` or `[…]` that opens at `start`.
    private static func blockEnd(_ s: Units, _ start: Int) -> Int {
        var depth = 0
        var i = start
        while i < s.count {
            switch s[i] {
            case 0x22:
                i = closingQuote(s, i + 1, 0x22, escapes: 0)
            case 0x7b, 0x5b:
                depth += 1
            case 0x7d, 0x5d:
                depth -= 1
                if depth == 0 { return i + 1 }
            default:
                break
            }
            i += 1
        }
        return s.count
    }

    // Card numbers, phone numbers and national ids.
    private static func hideNumbers(_ s: Units, _ patterns: Set<LogSpyPattern>) -> String? {
        let card = patterns.contains(.card)
        let phone = patterns.contains(.phone)
        let national = patterns.contains(.iranNationalId)
        guard card || phone || national else { return nil }
        let mobile = Units("09".utf16)
        var edit = Edit(s)
        let length = s.count
        func letterBefore(_ start: Int) -> Bool {
            start > 0 && (isLetter(s[start - 1]) || s[start - 1] == 0x2e)
        }
        // A full stop at the end of a sentence is not a decimal point.
        func letterAfter(_ end: Int) -> Bool {
            end < length && (isLetter(s[end]) || s[end] == 0x2e && end + 1 < length && isAlnum(s[end + 1]))
        }

        var i = 0
        while i < length {
            guard isDigit(s[i]) else {
                i += 1
                continue
            }
            // Digits with single spaces or dashes between them, as groups.
            let start = i
            var groups: [(Int, Int)] = []
            var digits = 0
            var group = i
            while true {
                while i < length, isDigit(s[i]) { i += 1 }
                groups.append((group, i))
                digits += i - group
                guard i + 1 < length, s[i] == 0x20 || s[i] == 0x2d, isDigit(s[i + 1]) else { break }
                i += 1
                group = i
            }
            if digits < 9 { continue }
            let end = i
            let glued = letterBefore(start) || letterAfter(end)
            if card, !glued, isCard(s, start, end, digits) {
                edit.replace(start, end)
                continue
            }
            if phone, !letterAfter(end) {
                if start > 0, s[start - 1] == 0x2b, digits <= 15 {
                    edit.replace(start - 1, end)
                    continue
                }
                if !glued, digits == 11, starts(s, mobile, at: start) {
                    edit.replace(start, end)
                    continue
                }
            }
            // One group on its own, next to other numbers.
            for (from, to) in groups where !letterBefore(from) && !letterAfter(to) {
                let size = to - from
                if card && groups.count > 1 && isCard(s, from, to, size)
                    || phone && size == 11 && starts(s, mobile, at: from)
                    || national && size == 10 && isNationalId(s, from) {
                    edit.replace(from, to)
                }
            }
        }
        return edit.result
    }

    // 13 to 19 digits that start with 2 to 6 and pass the Luhn sum. A time in
    // milliseconds starts with 1.
    private static func isCard(_ s: Units, _ start: Int, _ end: Int, _ digits: Int) -> Bool {
        guard digits >= 13, digits <= 19, s[start] >= 0x32, s[start] <= 0x36 else { return false }
        var sum = 0
        var odd = false
        for c in s[start..<end].reversed() where isDigit(c) {
            var d = Int(c) - 0x30
            if odd { d = d * 2 > 9 ? d * 2 - 9 : d * 2 }
            sum += d
            odd.toggle()
        }
        return sum % 10 == 0
    }

    private static func isNationalId(_ s: Units, _ start: Int) -> Bool {
        let digits = s[start..<(start + 10)].map { Int($0) - 0x30 }
        if Set(digits).count == 1 { return false }
        let rest = (0..<9).reduce(0) { $0 + digits[$1] * (10 - $1) } % 11
        return digits[9] == (rest < 2 ? rest : 11 - rest)
    }
}
