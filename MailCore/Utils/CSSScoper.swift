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

struct CSSScoper {
    static let maxInputLength = 512 * 1024
    static let maxDepth = 8

    static let matchingClosers: [Unicode.Scalar: Unicode.Scalar] = ["(": ")", "[": "]", "{": "}"]
    static let cssWhitespaces = CharacterSet(charactersIn: " \t\n")
    private static let combinators = CharacterSet(charactersIn: " \t\n>+~")
    private static let groupingRules: Set<String> = ["media", "supports", "container"]
    private static let rootSelectors = ["html", "body", ":root"]
    private static let leadingTrivia = #"^(?:[ \t\n]|<!--|-->|/\*[\s\S]*?\*/)*"#

    let scopeSelector: String

    func scope(_ css: String) -> String {
        guard css.utf8.count <= Self.maxInputLength else {
            return ""
        }

        let css = css.replacingOccurrences(of: #"\r\n?|\f"#, with: "\n", options: .regularExpression)
        let scopedCSS = scopeRules(css, depth: 0)

        guard scopedCSS.utf8.count <= 2 * Self.maxInputLength, !scopedCSS.lowercased().contains("</style") else {
            return ""
        }
        return scopedCSS
    }

    private func scopeRules(_ css: String, depth: Int) -> String {
        return CSSRuleScanner(css)
            .compactMap { scopeRule($0, depth: depth) }
            .joined(separator: "\n")
    }

    private func scopeRule(_ rule: CSSRuleScanner.Rule, depth: Int) -> String? {
        let prelude = rule.prelude
            .replacingOccurrences(of: Self.leadingTrivia, with: "", options: .regularExpression)
            .trimmingCharacters(in: Self.cssWhitespaces)

        guard let block = rule.block, !prelude.contains("}") else {
            return nil
        }

        if prelude.unicodeScalars.first == "@" {
            let name = String(scalars: prelude.unicodeScalars.dropFirst().prefix(while: \.isCSSNameScalar)).lowercased()
            guard Self.groupingRules.contains(name), depth < Self.maxDepth else {
                return nil
            }

            let scopedBlock = scopeRules(block, depth: depth + 1)
            return scopedBlock.isEmpty ? nil : "\(prelude) {\n\(scopedBlock)\n}"
        }

        guard !rule.hasNestedBlock else {
            return nil
        }

        let selectors = splitSelectorList(prelude).compactMap(scope(selector:))
        guard !selectors.isEmpty else {
            return nil
        }

        return "\(selectors.joined(separator: ", ")) {\(block)}"
    }

    private func splitSelectorList(_ prelude: String) -> [String] {
        let original = Array(prelude.unicodeScalars)
        let (scalars, isTopLevel) = analyze(original)

        return scalars.indices
            .split { isTopLevel[$0] && scalars[$0] == "," }
            .map { String(scalars: original[$0]).trimmingCharacters(in: Self.cssWhitespaces) }
    }

    private func scope(selector: String) -> String? {
        let original = Array(selector.unicodeScalars)
        let (scalars, isTopLevel) = analyze(original)
        guard var start = scalars.firstIndex(where: { !Self.cssWhitespaces.contains($0) }),
              scalars[start] != "+", scalars[start] != "~", !scalars.contains("&") else { return nil }

        var combinator = " "
        var pseudoElement = ""

        while start < scalars.count {
            let end = scalars[start...].indices.first { isTopLevel[$0] && Self.combinators.contains(scalars[$0]) } ?? scalars
                .count
            let compound = String(scalars: scalars[start ..< end]).lowercased()
            guard let root = Self.rootSelectors.first(where: { compound.hasPrefix($0) }) else { break }

            let qualifier = compound.dropFirst(root.count)
            if let next = qualifier.unicodeScalars.first {
                guard !next.isCSSNameScalar else { break }
                guard qualifier.hasPrefix("::"), end == scalars.count else { return nil }
                pseudoElement = String(qualifier)
            }

            combinator = " "
            start = end
            while start < scalars.count, Self.combinators.contains(scalars[start]) {
                if scalars[start] == "+" || scalars[start] == "~" {
                    return nil
                }
                if scalars[start] == ">" {
                    combinator = " > "
                }
                start += 1
            }
        }

        let rest = String(scalars: original[start...])
        return rest.isEmpty ? scopeSelector + pseudoElement : scopeSelector + combinator + rest
    }

    private func analyze(_ original: [Unicode.Scalar]) -> (scalars: [Unicode.Scalar], isTopLevel: [Bool]) {
        var scalars = original
        var isTopLevel = [Bool](repeating: false, count: scalars.count)
        var closers = [Unicode.Scalar]()
        var quote: Unicode.Scalar?
        var index = 0

        while index < scalars.count {
            let scalar = scalars[index]
            if scalar == "\\" {
                index += 2
                continue
            }

            if let openQuote = quote {
                if scalar == openQuote {
                    quote = nil
                }
            } else if scalar == "/", scalars.dropFirst(index + 1).first == "*" {
                let end = scalars.cssCommentEnd(from: index) ?? scalars.count
                scalars.replaceSubrange(index ..< end, with: repeatElement(" ", count: end - index))
                continue
            } else if scalar == "\"" || scalar == "'" {
                quote = scalar
            } else if scalar == closers.last {
                closers.removeLast()
            } else if let closer = Self.matchingClosers[scalar] {
                closers.append(closer)
            } else {
                isTopLevel[index] = closers.isEmpty
            }
            index += 1
        }

        return (scalars, isTopLevel)
    }
}
