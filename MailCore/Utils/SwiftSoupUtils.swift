/*
 Infomaniak Mail - iOS App
 Copyright (C) 2022 Infomaniak Network SA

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

import SwiftSoup

public struct SwiftSoupUtils {
    private let document: Document

    public init(document: Document) {
        self.document = document
    }

    public init(fromHTML html: String) throws {
        document = try SwiftSoup.parse(html)
    }

    public init(fromHTMLFragment html: String) throws {
        document = try SwiftSoup.parseBodyFragment(html)
    }

    @concurrent
    public func cleanBody() async throws -> Document {
        return try cleanDocument(headWhitelist: nil)
    }

    func extractCleanBodyText() throws -> String? {
        return try cleanDocument(headWhitelist: nil).body()?.text()
    }

    public func cleanDocumentForAttachmentReminder() -> String? {
        let classToRemove = [Constants.signatureHTMLClass, Constants.replyQuoteHTMLClass, Constants.forwardQuoteHTMLClass]

        for htmlElement in classToRemove {
            guard let selectedElements = try? document.select("div.\(htmlElement)") else { continue }
            for selectedElement in selectedElements {
                try? selectedElement.parent()?.removeChild(selectedElement)
            }
        }
        return try? document.text()
    }

    /// Sanitizes the whole document for display.
    ///
    /// Mutates the source document by dropping foreign subtrees: callers must not reuse the
    /// instance after this call.
    public func cleanCompleteDocument() async throws -> Document {
        // The Cleaner removes a non-whitelisted tag but keeps visiting its children, hoisting
        // allowed descendants back into the document. Drop foreign subtrees (SVG, MathML…) whole
        // beforehand so none of their content can leak into the cleaned mail.
        try removeForeignSubtrees(of: document)

        let cleanedDocument = try cleanDocument(headWhitelist: .headWhitelist)

        // We need to remove the tag <meta http-equiv="refresh" content="x">
        let metaRefreshTags = try await cleanedDocument.select("meta[http-equiv='refresh']")
        for metaRefreshTag in metaRefreshTags {
            try metaRefreshTag.parent()?.removeChild(metaRefreshTag)
        }

        // `<style>` content is serialized as raw text, so a literal closing marker inside it could
        // close the element during serialization and inject markup past this sanitizer. Reject any
        // style holding element children or such a marker, possibly split across several child nodes.
        // Rejected styles are collected and removed in one batched pass: per-element removeChild()
        // would shift and reindex the remaining siblings each time.
        var rejectedStyles = Elements()
        for styleElement in try await cleanedDocument.select("style") {
            let hasElementChildren = !styleElement.children().isEmpty()
            let hasEndMarker = try hasStyleEndMarker(styleElement)
            if hasElementChildren || hasEndMarker {
                rejectedStyles.add(styleElement)
            }
        }
        try rejectedStyles.remove()

        try copyDocumentType(from: document, to: cleanedDocument)

        return cleanedDocument
    }

    public func extractParentElement() async -> Element? {
        return document.body()?.children().first()
    }

    public func extractHTML(_ cssQuery: String) async throws -> String {
        guard let foundElement = try await document.select(cssQuery).first() else { throw SwiftSoupError.elementNotFound }

        let htmlContent = try foundElement.outerHtml()
        return htmlContent
    }

    public func extractText() async throws -> String? {
        return try document.body()?.text()
    }

    public func extractInlineImageContentIds() async throws -> Set<String> {
        let references = try await Self.inlineImageReferences(in: document)
        return Set(references.map(\.contentId))
    }

    static func inlineImageReferences(in document: Document) async throws -> [InlineImageReference] {
        let elements = try await document.select("img[src], [background]")
        try Task.checkCancellation()

        var references = [InlineImageReference]()
        for element in elements {
            for attribute in InlineImageReference.attributes(of: element) {
                let source = try element.attr(attribute)
                if let contentId = inlineImageContentId(from: source) {
                    references.append(InlineImageReference(element: element, attribute: attribute, contentId: contentId))
                }
            }
        }
        return references
    }

    static func inlineImageContentId(from source: String) -> String? {
        let decodedSource = source.removingPercentEncoding ?? source
        guard decodedSource.prefix(4).lowercased() == "cid:" else { return nil }
        let contentId = String(decodedSource.dropFirst(4))
        return contentId.isEmpty ? nil : contentId
    }

    private func cleanDocument(headWhitelist: Whitelist?) throws -> Document {
        let cleanedDocument = try Cleaner(headWhitelist: headWhitelist, bodyWhitelist: .extendedBodyWhitelist).clean(document)
        try unwrapDoubleBody(of: cleanedDocument)
        return cleanedDocument
    }

    // SVG and MathML are the two foreign roots the HTML parser can produce.
    private func removeForeignSubtrees(of document: Document) throws {
        // Batched removal: per-element removeChild() would shift and reindex the
        // remaining siblings on every removal, making this pass quadratic.
        try document.select("svg, math").remove()
    }

    private func hasStyleEndMarker(_ styleElement: Element) throws -> Bool {
        let childNodes = styleElement.getChildNodes()
        guard !childNodes.isEmpty else { return false }

        let rawContent: String
        if childNodes.count == 1, let dataNode = childNodes[0] as? DataNode {
            rawContent = dataNode.getWholeData()
        } else {
            // A marker can span several nodes once serialized.
            rawContent = try styleElement.html()
        }
        return rawContent.range(of: "</style", options: .caseInsensitive) != nil
    }

    // When we call the method clean from SwiftSoup, it might wrap the
    // body in another body.
    // We want to unwrap this nested body.
    private func unwrapDoubleBody(of document: Document) throws {
        guard let body = document.body() else {
            return
        }

        guard body.childNodeSize() == 1 && body.children().count == 1 && body.child(0).tagName() == "body" else {
            return
        }

        try body.child(0).unwrap()
    }

    private func copyDocumentType(from dirtyDocument: Document, to cleanedDocument: Document) throws {
        guard let documentType = dirtyDocument.getChildNodes().first as? DocumentType else {
            return
        }
        try cleanedDocument.insertChildren(0, [documentType])
    }
}

public extension SwiftSoupUtils {
    enum SwiftSoupError: Error {
        case elementNotFound
    }
}

struct InlineImageReference {
    let element: Element
    let attribute: String
    let contentId: String

    static func attributes(of element: Element) -> [String] {
        var attributes = [String]()
        if element.tagName() == "img" && element.hasAttr("src") {
            attributes.append("src")
        }
        if element.hasAttr("background") {
            attributes.append("background")
        }
        return attributes
    }

    static func restoredAttribute(of element: Element) -> String {
        return element.tagName() == "img" ? "src" : "background"
    }
}
