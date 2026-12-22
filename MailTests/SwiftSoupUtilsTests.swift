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

@testable import MailCore
import SwiftSoup
import Testing

@Suite struct SwiftSoupUtilsTests {
    // MARK: - Foreign subtrees

    @Test("Foreign subtrees are removed whole, without hoisting their HTML descendants")
    func removesForeignSubtreesWithoutHoisting() async throws {
        let html = """
        <p>Before</p>
        <svg><foreignObject><p>SVG label</p></foreignObject></svg>
        <math><mtext><span>Math label</span></mtext></math>
        <p>After</p>
        """
        let cleaned = try await SwiftSoupUtils(fromHTML: html).cleanCompleteDocument()

        #expect(try paragraphTexts(cleaned) == ["Before", "After"])
        #expect(try elementCount(cleaned, "svg, math") == 0)
        let text = bodyText(cleaned)
        #expect(text.contains("Before") && text.contains("After"))
        #expect(!text.contains("SVG label") && !text.contains("Math label"))
    }

    @Test("Uppercase foreign root is removed")
    func removesUppercaseForeignRoot() async throws {
        let cleaned = try await SwiftSoupUtils(fromHTML: "<p>ok</p><SVG><P>leak</P></SVG>").cleanCompleteDocument()

        #expect(try elementCount(cleaned, "svg") == 0)
        #expect(bodyText(cleaned) == "ok")
    }

    @Test("Nested foreign roots are removed")
    func removesNestedForeignRoots() async throws {
        let cleaned = try await SwiftSoupUtils(fromHTML: "<p>ok</p><svg><svg><p>n</p></svg></svg>").cleanCompleteDocument()

        #expect(try elementCount(cleaned, "svg") == 0)
        #expect(bodyText(cleaned) == "ok")
    }

    @Test("Many sibling foreign roots mixed with legitimate content are removed in one batch")
    func removesManyForeignRootsInBatch() async throws {
        var html = ""
        for index in 0 ..< 50 {
            html.append("<p>legit \(index)</p><svg><p>leak \(index)</p></svg><math><mtext>mathleak \(index)</mtext></math>")
        }
        let cleaned = try await SwiftSoupUtils(fromHTML: html).cleanCompleteDocument()

        #expect(try elementCount(cleaned, "svg, math") == 0)
        #expect(try elementCount(cleaned, "p") == 50)
        let text = bodyText(cleaned)
        #expect(!text.contains("leak"))
    }

    // MARK: - Style guard

    @Test("Style with element children is removed")
    func removesStyleWithElementChildren() async throws {
        let cleaned = try await SwiftSoupUtils(document: styleWithElementChildrenDocument()).cleanCompleteDocument()

        #expect(try elementCount(cleaned, "style") == 0)
        #expect(bodyText(cleaned) == "Message")
    }

    @Test("Style whose marker is split across several DataNodes is removed, legitimate styles kept")
    func removesStyleWithSplitClosingMarker() async throws {
        let cleaned = try await SwiftSoupUtils(document: closingMarkerDocument()).cleanCompleteDocument()

        #expect(try headStyleHtmls(cleaned) == ["p { color: red; }"])
        #expect(try bodyStyleHtmls(cleaned) == ["p { color: blue; }"])
    }

    @Test("Style holding a literal closing marker in a single DataNode is removed")
    func removesStyleWithSingleClosingMarker() async throws {
        let cleaned = try await SwiftSoupUtils(document: singleMarkerDocument()).cleanCompleteDocument()

        #expect(try elementCount(cleaned, "style") == 0)
        #expect(bodyText(cleaned) == "keep")
    }

    @Test("Style holding a literal closing marker in a TextNode is removed")
    func removesTextNodeWithClosingMarker() async throws {
        let cleaned = try await SwiftSoupUtils(document: textNodeWithMarkerDocument()).cleanCompleteDocument()

        #expect(try elementCount(cleaned, "style") == 0)
        #expect(bodyText(cleaned) == "keep")
    }

    @Test("Many sibling rejected styles interspersed with legitimate styles are removed in one batch")
    func removesManyRejectedStylesInBatch() async throws {
        let cleaned = try await SwiftSoupUtils(document: manyRejectedStylesDocument()).cleanCompleteDocument()
        let remainingStyles = try styleHtmls(cleaned)

        #expect(remainingStyles.count == 50)
        #expect(remainingStyles.allSatisfy { $0.contains("keep") && !$0.contains("teal") && !$0.contains("Not CSS") })
        #expect(try elementCount(cleaned, "b") == 0)
    }

    @Test("Entity-encoded closing marker cannot inject markup and its style is kept")
    func keepsEntityEncodedMarkerInert() async throws {
        let html = "<p>Hi</p><style>p:before { content: \"&lt;/style&gt;&lt;img src=x&gt;\"; }</style>"
        let cleaned = try await SwiftSoupUtils(fromHTML: html).cleanCompleteDocument()
        let serialized = try cleaned.outerHtml()

        #expect(try elementCount(cleaned, "style") == 1)
        #expect(serialized.contains("&lt;/style&gt;"))
        #expect(!serialized.contains("<img"))
    }

    @Test("Foreign content inside a style stays raw text and the style is kept")
    func keepsForeignContentInsideStyleAsRawText() async throws {
        let cleaned = try await SwiftSoupUtils(fromHTML: "<p>a</p><style><svg><p>x</p></svg>color:red</style>")
            .cleanCompleteDocument()
        let styles = try styleHtmls(cleaned)

        #expect(try elementCount(cleaned, "svg") == 0)
        #expect(try elementCount(cleaned, "style p") == 0)
        #expect(styles.count == 1 && styles[0].contains("color:red"))
    }

    // MARK: - Legitimate content

    @Test("Legitimate styles and content survive both passes")
    func keepsLegitimateContent() async throws {
        let html = """
        <!DOCTYPE html><html><head><style>p { color: red; }</style></head>
        <body><p>Hello</p><style>p { color: blue; }</style></body></html>
        """
        let cleaned = try await SwiftSoupUtils(fromHTML: html).cleanCompleteDocument()

        #expect(try headStyleHtmls(cleaned) == ["p { color: red; }"])
        #expect(try bodyStyleHtmls(cleaned) == ["p { color: blue; }"])
        #expect(cleaned.getChildNodes().first is DocumentType)
    }

    // MARK: - Helpers (synchronous on purpose: in sync context the sync SwiftSoup overloads are selected)

    private func bodyText(_ document: Document) -> String {
        return (try? document.body()?.text()) ?? "<nil>"
    }

    private func paragraphTexts(_ document: Document) throws -> [String] {
        return try document.select("p").array().map { try $0.text() }
    }

    private func elementCount(_ document: Document, _ query: String) throws -> Int {
        return try document.select(query).array().count
    }

    private func styleHtmls(_ document: Document) throws -> [String] {
        return try document.select("style").array().map { try $0.html() }
    }

    private func headStyleHtmls(_ document: Document) throws -> [String] {
        return try document.head()!.select("style").array().map { try $0.html() }
    }

    private func bodyStyleHtmls(_ document: Document) throws -> [String] {
        return try document.body()!.select("style").array().map { try $0.html() }
    }

    private func styleWithElementChildrenDocument() throws -> Document {
        let document = try SwiftSoup.parse("<p>Message</p>")
        let style = try document.body()!.appendElement("style")
        try style.appendElement("b").text("Not CSS")
        return document
    }

    private func closingMarkerDocument() throws -> Document {
        let document = try SwiftSoup
            .parse("<head><style>p { color: red; }</style></head><body><style>p { color: blue; }</style></body>")
        let headStyle = try document.head()!.appendElement("style")
        try headStyle.appendChild(DataNode(Array("/* </St".utf8), Array("".utf8)))
        try headStyle.appendChild(DataNode(Array("YlE */".utf8), Array("".utf8)))
        let bodyStyle = try document.body()!.appendElement("style")
        try bodyStyle.appendChild(DataNode(Array("/* </StYlE */".utf8), Array("".utf8)))
        return document
    }

    private func singleMarkerDocument() throws -> Document {
        let document = try SwiftSoup.parse("<p>keep</p>")
        let style = try document.body()!.appendElement("style")
        try style.appendChild(DataNode(Array("/* </style */ p { color: teal; }".utf8), Array("".utf8)))
        return document
    }

    private func textNodeWithMarkerDocument() throws -> Document {
        let document = try SwiftSoup.parse("<p>keep</p>")
        let style = try document.body()!.appendElement("style")
        try style.appendChild(TextNode(Array("<! bogus > css".utf8), Array("".utf8)))
        try style.appendText("/* </style */ p { color: teal; }")
        return document
    }

    private func manyRejectedStylesDocument() throws -> Document {
        let document = try SwiftSoup.parse("<p>Message</p>")
        for index in 0 ..< 50 {
            let legitimate = try document.body()!.appendElement("style")
            try legitimate.appendText("/* keep \(index) */ p { color: blue; }")
            let marked = try document.body()!.appendElement("style")
            try marked.appendChild(DataNode(Array("/* </style */ p { color: teal; }".utf8), Array("".utf8)))
            let childed = try document.body()!.appendElement("style")
            try childed.appendElement("b").text("Not CSS")
        }
        return document
    }
}
