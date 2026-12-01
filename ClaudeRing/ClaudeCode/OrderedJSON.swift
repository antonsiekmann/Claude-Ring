import Foundation

/// A JSON value that keeps the key order of objects and the exact text of
/// numbers, so a file can be edited without reformatting everything else.
/// Serializes in the layout found in a file (see `Layout`), by default like
/// `JSON.stringify(value, null, 2)`, which is how Claude Code writes its
/// settings.
indirect enum OrderedJSON: Equatable, Sendable {
    case object([(key: String, value: OrderedJSON)])
    case array([OrderedJSON])
    case string(String)
    /// The number exactly as written in the source.
    case number(String)
    case bool(Bool)
    case null

    static func == (lhs: OrderedJSON, rhs: OrderedJSON) -> Bool {
        switch (lhs, rhs) {
        case let (.object(a), .object(b)):
            a.count == b.count && zip(a, b).allSatisfy { $0.key == $1.key && $0.value == $1.value }
        case let (.array(a), .array(b)): a == b
        case let (.string(a), .string(b)): a == b
        case let (.number(a), .number(b)): a == b
        case let (.bool(a), .bool(b)): a == b
        case (.null, .null): true
        default: false
        }
    }

    // MARK: Access

    subscript(key: String) -> OrderedJSON? {
        guard case .object(let members) = self else { return nil }
        return members.first { $0.key == key }?.value
    }

    var arrayValue: [OrderedJSON]? {
        if case .array(let elements) = self { elements } else { nil }
    }

    var stringValue: String? {
        if case .string(let string) = self { string } else { nil }
    }

    /// Replaces the value for `key`, keeping its position, or appends it.
    /// Passing nil removes the key.
    mutating func set(_ key: String, _ value: OrderedJSON?) {
        guard case .object(var members) = self else { return }
        if let index = members.firstIndex(where: { $0.key == key }) {
            if let value {
                members[index].value = value
            } else {
                members.remove(at: index)
            }
        } else if let value {
            members.append((key, value))
        }
        self = .object(members)
    }

    // MARK: Parsing

    struct ParseError: Error, Equatable {
        let offset: Int
    }

    init(parsing data: Data) throws {
        var parser = Parser(bytes: Array(data))
        parser.skipWhitespace()
        self = try parser.parseValue()
        parser.skipWhitespace()
        guard parser.isAtEnd else { throw ParseError(offset: parser.index) }
    }

    private struct Parser {
        let bytes: [UInt8]
        var index = 0

        var isAtEnd: Bool { index >= bytes.count }

        mutating func skipWhitespace() {
            while index < bytes.count, [0x20, 0x0A, 0x0D, 0x09].contains(bytes[index]) {
                index += 1
            }
        }

        mutating func parseValue() throws -> OrderedJSON {
            guard index < bytes.count else { throw ParseError(offset: index) }
            switch bytes[index] {
            case UInt8(ascii: "{"): return try parseObject()
            case UInt8(ascii: "["): return try parseArray()
            case UInt8(ascii: "\""): return .string(try parseString())
            case UInt8(ascii: "t"): try expect("true"); return .bool(true)
            case UInt8(ascii: "f"): try expect("false"); return .bool(false)
            case UInt8(ascii: "n"): try expect("null"); return .null
            default: return try parseNumber()
            }
        }

        mutating func parseObject() throws -> OrderedJSON {
            index += 1
            var members: [(key: String, value: OrderedJSON)] = []
            skipWhitespace()
            if try consume("}") { return .object(members) }
            while true {
                skipWhitespace()
                guard index < bytes.count, bytes[index] == UInt8(ascii: "\"") else { throw ParseError(offset: index) }
                let key = try parseString()
                skipWhitespace()
                guard try consume(":") else { throw ParseError(offset: index) }
                skipWhitespace()
                members.append((key, try parseValue()))
                skipWhitespace()
                if try consume(",") { continue }
                if try consume("}") { return .object(members) }
                throw ParseError(offset: index)
            }
        }

        mutating func parseArray() throws -> OrderedJSON {
            index += 1
            var elements: [OrderedJSON] = []
            skipWhitespace()
            if try consume("]") { return .array(elements) }
            while true {
                skipWhitespace()
                elements.append(try parseValue())
                skipWhitespace()
                if try consume(",") { continue }
                if try consume("]") { return .array(elements) }
                throw ParseError(offset: index)
            }
        }

        mutating func parseString() throws -> String {
            index += 1 // opening quote
            var scalars = String.UnicodeScalarView()
            var raw: [UInt8] = []

            func flushRaw() throws {
                guard !raw.isEmpty else { return }
                guard let text = String(bytes: raw, encoding: .utf8) else { throw ParseError(offset: index) }
                scalars.append(contentsOf: text.unicodeScalars)
                raw.removeAll()
            }

            while index < bytes.count {
                let byte = bytes[index]
                index += 1
                switch byte {
                case UInt8(ascii: "\""):
                    try flushRaw()
                    return String(scalars)
                case UInt8(ascii: "\\"):
                    try flushRaw()
                    guard index < bytes.count else { throw ParseError(offset: index) }
                    let escape = bytes[index]
                    index += 1
                    switch escape {
                    case UInt8(ascii: "\""): scalars.append("\"")
                    case UInt8(ascii: "\\"): scalars.append("\\")
                    case UInt8(ascii: "/"): scalars.append("/")
                    case UInt8(ascii: "b"): scalars.append("\u{08}")
                    case UInt8(ascii: "f"): scalars.append("\u{0C}")
                    case UInt8(ascii: "n"): scalars.append("\n")
                    case UInt8(ascii: "r"): scalars.append("\r")
                    case UInt8(ascii: "t"): scalars.append("\t")
                    case UInt8(ascii: "u"):
                        var code = try parseHex4()
                        if (0xD800...0xDBFF).contains(code), try consume("\\"), try consume("u") {
                            let low = try parseHex4()
                            guard (0xDC00...0xDFFF).contains(low) else { throw ParseError(offset: index) }
                            code = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00)
                        }
                        guard let scalar = Unicode.Scalar(code) else { throw ParseError(offset: index) }
                        scalars.append(scalar)
                    default:
                        throw ParseError(offset: index)
                    }
                default:
                    raw.append(byte)
                }
            }
            throw ParseError(offset: index)
        }

        mutating func parseHex4() throws -> UInt32 {
            guard index + 4 <= bytes.count,
                  let text = String(bytes: bytes[index..<index + 4], encoding: .ascii),
                  let value = UInt32(text, radix: 16)
            else { throw ParseError(offset: index) }
            index += 4
            return value
        }

        mutating func parseNumber() throws -> OrderedJSON {
            let start = index
            let allowed = Set("+-0123456789.eE".utf8)
            while index < bytes.count, allowed.contains(bytes[index]) {
                index += 1
            }
            guard index > start, let text = String(bytes: bytes[start..<index], encoding: .ascii),
                  Double(text) != nil
            else { throw ParseError(offset: start) }
            return .number(text)
        }

        mutating func expect(_ literal: String) throws {
            for byte in literal.utf8 {
                guard index < bytes.count, bytes[index] == byte else { throw ParseError(offset: index) }
                index += 1
            }
        }

        mutating func consume(_ character: Character) throws -> Bool {
            guard index < bytes.count, let ascii = character.asciiValue, bytes[index] == ascii else { return false }
            index += 1
            return true
        }
    }

    // MARK: Serializing

    /// How the text of a JSON file is laid out, as far as an edit keeps it:
    /// the indentation, the line breaks, the spacing around colons and, on a
    /// single line, after commas, and whether the text ends with a line
    /// break. Anything else, such as blank lines or a short array on one
    /// line in an indented file, comes out like `JSON.stringify` writes it.
    struct Layout: Equatable, Sendable {
        /// One level of indentation, such as two spaces or a tab; nil puts
        /// everything on a single line.
        var indent: String? = "  "
        /// "\n", or "\r\n" as on Windows.
        var newline = "\n"
        /// Between a key and its value, such as ": ".
        var colon = ": "
        /// Between the members of an object or array on a single line, such
        /// as ", "; indented lines end with a bare comma.
        var comma = ","
        /// Whether the text ends with a line break.
        var endsWithNewline = true

        /// How Claude Code writes its settings: like
        /// `JSON.stringify(value, null, 2)`, with a line break at the end.
        static let claudeCode = Layout()
    }

    /// The text in `layout`, without the line break at its end.
    func serialized(_ layout: Layout = .claudeCode) -> String {
        var output = ""
        write(to: &output, level: 0, layout: layout)
        return output
    }

    private func write(to output: inout String, level: Int, layout: Layout) {
        /// Where a member at `level`, or the closing bracket before it,
        /// starts: on a line of its own, indented, or right where the text is.
        func start(_ level: Int) -> String {
            guard let indent = layout.indent else { return "" }
            return layout.newline + String(repeating: indent, count: level)
        }
        let comma = layout.indent == nil ? layout.comma : ","
        switch self {
        case .object(let members):
            guard !members.isEmpty else { output += "{}"; return }
            output += "{"
            for (offset, member) in members.enumerated() {
                output += (offset > 0 ? comma : "") + start(level + 1) + Self.quoted(member.key) + layout.colon
                member.value.write(to: &output, level: level + 1, layout: layout)
            }
            output += start(level) + "}"
        case .array(let elements):
            guard !elements.isEmpty else { output += "[]"; return }
            output += "["
            for (offset, element) in elements.enumerated() {
                output += (offset > 0 ? comma : "") + start(level + 1)
                element.write(to: &output, level: level + 1, layout: layout)
            }
            output += start(level) + "]"
        case .string(let string):
            output += Self.quoted(string)
        case .number(let text):
            output += text
        case .bool(let value):
            output += value ? "true" : "false"
        case .null:
            output += "null"
        }
    }

    /// Escapes like `JSON.stringify`: quotes, backslashes and control
    /// characters; everything else, including non-ASCII, stays as is.
    private static func quoted(_ string: String) -> String {
        var result = "\""
        for scalar in string.unicodeScalars {
            switch scalar {
            case "\"": result += "\\\""
            case "\\": result += "\\\\"
            case "\n": result += "\\n"
            case "\r": result += "\\r"
            case "\t": result += "\\t"
            case "\u{08}": result += "\\b"
            case "\u{0C}": result += "\\f"
            case let control where control.value < 0x20:
                result += String(format: "\\u%04x", control.value)
            default:
                result.unicodeScalars.append(scalar)
            }
        }
        return result + "\""
    }
}

extension OrderedJSON.Layout {
    /// The layout of the JSON text in `data`. What the text doesn't show,
    /// such as the indentation of `{}`, stays Claude Code's.
    init(of data: Data) {
        self.init()
        let bytes = Array(data)
        let isBlank = { (byte: UInt8) in byte == UInt8(ascii: " ") || byte == UInt8(ascii: "\t") }
        let isLineBreak = { (byte: UInt8) in byte == UInt8(ascii: "\n") || byte == UInt8(ascii: "\r") }
        guard let first = bytes.firstIndex(where: { !isBlank($0) && !isLineBreak($0) }),
              let last = bytes.lastIndex(where: { !isBlank($0) && !isLineBreak($0) })
        else { return }

        endsWithNewline = bytes.last == UInt8(ascii: "\n")
        if let lineFeed = bytes.firstIndex(of: UInt8(ascii: "\n")), lineFeed > 0, bytes[lineFeed - 1] == UInt8(ascii: "\r") {
            newline = "\r\n"
        }

        /// The spaces and tabs after `index`; nil when a line break follows them.
        func blanks(after index: Int) -> String? {
            var end = index + 1
            while end <= last, isBlank(bytes[end]) { end += 1 }
            guard end <= last, !isLineBreak(bytes[end]) else { return nil }
            return String(decoding: bytes[(index + 1)..<end], as: UTF8.self)
        }
        /// The spaces and tabs before `index`; nil when a line break comes before them.
        func blanks(before index: Int) -> String? {
            var start = index
            while start > first, isBlank(bytes[start - 1]) { start -= 1 }
            guard start > first, !isLineBreak(bytes[start - 1]) else { return nil }
            return String(decoding: bytes[start..<index], as: UTF8.self)
        }

        var firstIndent: String?
        var firstComma: String?
        var hasColon = false, hasComma = false, hasMembers = false, spansLines = false
        var index = first
        while index <= last {
            let byte = bytes[index]
            switch byte {
            case UInt8(ascii: "\""):
                // Skips the string: a colon, comma or bracket in it is text.
                index += 1
                while index <= last, bytes[index] != UInt8(ascii: "\"") {
                    index += bytes[index] == UInt8(ascii: "\\") ? 2 : 1
                }
            case UInt8(ascii: "{"), UInt8(ascii: "["):
                let next = bytes[(index + 1)..<(last + 1)].first { !isBlank($0) && !isLineBreak($0) }
                if let next, next != UInt8(ascii: "}"), next != UInt8(ascii: "]") {
                    hasMembers = true
                }
            case UInt8(ascii: ":") where !hasColon:
                hasColon = true
                if let before = blanks(before: index), let after = blanks(after: index) {
                    colon = before + ":" + after
                }
            case UInt8(ascii: ",") where !hasComma:
                hasComma = true
                firstComma = blanks(after: index).map { "," + $0 }
            case UInt8(ascii: "\n"), UInt8(ascii: "\r"):
                spansLines = true
                // The first indented line holds the first member, one level deep.
                if firstIndent == nil, byte == UInt8(ascii: "\n") {
                    var end = index + 1
                    while end <= last, isBlank(bytes[end]) { end += 1 }
                    if end > index + 1, end <= last, !isLineBreak(bytes[end]) {
                        firstIndent = String(decoding: bytes[(index + 1)..<end], as: UTF8.self)
                    }
                }
            default:
                break
            }
            index += 1
        }

        if !spansLines, hasMembers {
            indent = nil
            // With a single member there is no comma to go by.
            comma = firstComma ?? (colon.hasSuffix(" ") ? ", " : ",")
        } else if let firstIndent {
            indent = firstIndent
        }
    }
}
