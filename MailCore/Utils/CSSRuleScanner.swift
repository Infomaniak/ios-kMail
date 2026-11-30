/*
 Infomaniak Mail - iOS App
 Copyright (C) 2026 Infomaniak Network SA

 This program is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 This program is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with this program. If not, see <http://www.gnu.org/licenses/>.
 */

import Foundation

struct CSSRuleScanner: Sequence, IteratorProtocol {
    struct Rule {
        let prelude: String
        let block: String?
        let hasNestedBlock: Bool
    }

    struct MalformedCSSError: Error {}

    private let scalars: [Unicode.Scalar]
    private var index = 0
    private var hasNestedBlock = false

    init(_ css: String) {
        scalars = Array(css.unicodeScalars)
    }

    mutating func next() -> Rule? {
        return try? nextRule()
    }

    private mutating func nextRule() throws -> Rule? {
        let (prelude, terminator) = try consume(until: ["{", ";"])

        switch terminator {
        case "{":
            let (block, end) = try consume(until: ["}"])
            guard end != nil else {
                throw MalformedCSSError()
            }
            return Rule(prelude: prelude, block: block, hasNestedBlock: hasNestedBlock)
        case ";":
            return Rule(prelude: prelude, block: nil, hasNestedBlock: false)
        default:
            return nil
        }
    }

    private mutating func consume(until terminators: Set<Unicode.Scalar>) throws -> (String, Unicode.Scalar?) {
        var text = String.UnicodeScalarView()
        var closers = [Unicode.Scalar]()
        hasNestedBlock = false

        while let scalar = peek() {
            if closers.isEmpty, terminators.contains(scalar) {
                index += 1
                return (String(text), scalar)
            }

            if scalar == "\"" || scalar == "'" {
                try text.append(contentsOf: consumeString())
            } else if scalar == "/", peek(offset: 1) == "*" {
                try text.append(contentsOf: consumeComment())
            } else if scalar.isCSSNameScalar || isValidEscape() {
                let (raw, name) = consumeName()
                text.append(contentsOf: raw)
                if peek() == "(", String(scalars: name.suffix(3)).lowercased() == "url" {
                    try text.append(contentsOf: consumeUnquotedURL())
                }
            } else {
                if scalar == closers.last {
                    closers.removeLast()
                } else if let closer = CSSScoper.matchingClosers[scalar] {
                    closers.append(closer)
                    hasNestedBlock = hasNestedBlock || scalar == "{"
                }
                text.append(scalar)
                index += 1
            }
        }

        return (String(text), nil)
    }

    private mutating func consumeString() throws -> ArraySlice<Unicode.Scalar> {
        let start = index
        index += 1
        while let scalar = peek() {
            index += scalar == "\\" ? 2 : 1
            if scalar == scalars[start] {
                return scalars[start ..< index]
            } else if scalar == "\n" {
                throw MalformedCSSError()
            }
        }
        throw MalformedCSSError()
    }

    private mutating func consumeComment() throws -> ArraySlice<Unicode.Scalar> {
        guard let end = scalars.cssCommentEnd(from: index) else { throw MalformedCSSError() }
        defer {
            index = end
        }

        return scalars[index ..< end]
    }

    private mutating func consumeName() -> (raw: ArraySlice<Unicode.Scalar>, name: [Unicode.Scalar]) {
        let start = index
        var name = [Unicode.Scalar]()

        while let scalar = peek() {
            if scalar.isCSSNameScalar {
                name.append(scalar)
                index += 1
            } else if isValidEscape() {
                index += 1
                name.append(consumeEscapedScalar())
            } else {
                break
            }
        }
        return (scalars[start ..< index], name)
    }

    private mutating func consumeEscapedScalar() -> Unicode.Scalar {
        let hexDigits = scalars[index...].prefix(6).prefix { $0.properties.isASCIIHexDigit }
        guard !hexDigits.isEmpty else {
            guard let scalar = peek() else { return "\u{FFFD}" }
            index += 1
            return scalar
        }

        index += hexDigits.count
        if let whitespace = peek(), CSSScoper.cssWhitespaces.contains(whitespace) {
            index += 1
        }
        return Unicode.Scalar(UInt32(String(scalars: hexDigits), radix: 16) ?? 0) ?? "\u{FFFD}"
    }

    private mutating func consumeUnquotedURL() throws -> ArraySlice<Unicode.Scalar> {
        let argument = scalars[(index + 1)...].first { !CSSScoper.cssWhitespaces.contains($0) }
        guard argument != "\"" && argument != "'" else { return [] }

        let start = index
        var closers = [Unicode.Scalar]()
        index += 1
        while let scalar = peek() {
            index += scalar == "\\" ? 2 : 1
            if scalar == ")" && closers.isEmpty {
                return scalars[start ..< index]
            } else if scalar == closers.last {
                closers.removeLast()
            } else if scalar == "[" || scalar == "{" {
                closers.append(scalar == "[" ? "]" : "}")
            } else if "\"'()".unicodeScalars.contains(scalar) || (scalar == "/" && peek() == "*") {
                throw MalformedCSSError()
            }
        }
        throw MalformedCSSError()
    }

    private func isValidEscape() -> Bool {
        return peek() == "\\" && peek(offset: 1) != "\n"
    }

    private func peek(offset: Int = 0) -> Unicode.Scalar? {
        let position = index + offset
        return position < scalars.count ? scalars[position] : nil
    }
}

extension String {
    init(scalars: some Sequence<Unicode.Scalar>) {
        self.init(String.UnicodeScalarView(scalars))
    }
}

extension Unicode.Scalar {
    private static let cssNameScalars = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))

    var isCSSNameScalar: Bool {
        return !isASCII || Self.cssNameScalars.contains(self)
    }
}

extension [Unicode.Scalar] {
    func cssCommentEnd(from start: Int) -> Int? {
        return indices.dropFirst(start + 3).first { self[$0 - 1] == "*" && self[$0] == "/" }.map { $0 + 1 }
    }
}
