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

struct InlineAttachmentTests {
    @Test("Only complete image CID references hide inline attachments")
    func matchesCompleteImageContentIds() async throws {
        let body = """
        <p>logo</p>
        <a href="cid:linked">link</a>
        <div data-image="cid:attribute"></div>
        <!-- <img src="cid:comment"> -->
        <img src="https://example.com/remote">
        <img src="cid:logo-banner">
        <img src="cid:logo-banner">
        """
        let contentIds = try await SwiftSoupUtils(fromHTML: body).extractInlineImageContentIds()

        #expect(contentIds == ["logo-banner"])
        #expect(isInline("logo-banner", contentIds: contentIds))
        for contentId in ["logo", "linked", "attribute", "comment", "remote", "unreferenced", ""] {
            #expect(!isInline(contentId, contentIds: contentIds))
        }
        #expect(!isInline(nil, contentIds: contentIds))
        #expect(!isInline("logo-banner", disposition: .attachment, contentIds: contentIds))
    }

    @Test("Classification and rendering resolve the same complete decoded image CID", arguments: [
        ("cid:logo&amp;banner", "logo&banner"),
        ("cid:logo%40example.com", "logo@example.com"),
        ("CID:Logo", "Logo"),
        ("cid:logo%2540example.com", "logo%40example.com")
    ])
    func followsRendererDecoding(source: String, contentId: String) async throws {
        let body = """
        <p>\(source)</p>
        <a href="\(source)">link</a>
        <IMG SRC='\(source)'>
        <img src="\(source)-banner">
        <img src="cid:">
        """
        let contentIds = try await SwiftSoupUtils(fromHTML: body).extractInlineImageContentIds()

        #expect(contentIds == [contentId, "\(contentId)-banner"])
        #expect(isInline(contentId, contentIds: contentIds))
        #expect(!isInline(contentId.lowercased() + "-missing", contentIds: contentIds))
        let processor = BodyImageProcessor()
        let attachment = Attachment(
            partId: "1", mimeType: "image/png", size: 1, name: "synthetic.png",
            disposition: .inline, contentId: contentId
        )
        let annotatedBody = try #require(await processor.appendDataCIDAttributeToImages(body: body, attachments: [attachment]))
        let renderedBody = try #require(await processor.injectImagesInBody(
            body: annotatedBody,
            attachments: [attachment][...],
            base64Images: [ImageBase64AndMime("AQ==", "image/png")]
        ))
        let renderedDocument = try await SwiftSoup.parse(renderedBody)
        let renderedImages = try await renderedDocument.select("img[src]").array()
        #expect(try renderedImages[0].attr("src") == "data:image/png;base64,AQ==")
        #expect(try renderedImages[0].attr("data-cid") == contentId)
        #expect(try renderedImages[1].attr("src") == source.replacingOccurrences(of: "&amp;", with: "&") + "-banner")
        #expect(try renderedImages[2].attr("src") == "cid:")
        let link = try await renderedDocument.select("a").first()
        let text = try await renderedDocument.select("p").text()
        #expect(try link?.attr("href") == source.replacingOccurrences(of: "&amp;", with: "&"))
        #expect(text == source.replacingOccurrences(of: "&amp;", with: "&"))
    }

    @Test("Invalid percent escapes fall back to the raw CID and different CID case remains unresolved")
    func resolvesInvalidEscapesRaw() async throws {
        let body = #"<img src="cid:logo%ZZ"><img src="CID:Logo">"#
        let contentIds = try await SwiftSoupUtils(fromHTML: body).extractInlineImageContentIds()
        #expect(contentIds == ["logo%ZZ", "Logo"])
        #expect(isInline("logo%ZZ", contentIds: contentIds))
        #expect(!isInline("logo", contentIds: contentIds))
        let document = try await SwiftSoup.parse(body)
        let references = try await SwiftSoupUtils.inlineImageReferences(in: document)
        try BodyImageMutator().replaceContentIdForBase64Image(
            in: references, contentId: "logo", mimeType: "image/png", contentBase64Encoded: "AQ=="
        )
        #expect(try references.map { try $0.element.attr("src") } == ["cid:logo%ZZ", "CID:Logo"])
    }

    @Test("CID background attributes are classified, injected and annotated")
    func resolvesBackgroundAttributes() async throws {
        let body = """
        <table background="cid:background"><tr><td background="cid:background-cell">cell</td></tr></table>
        """
        let contentIds = try await SwiftSoupUtils(fromHTML: body).extractInlineImageContentIds()
        #expect(contentIds == ["background", "background-cell"])

        let processor = BodyImageProcessor()
        let attachment = Attachment(
            partId: "1", mimeType: "image/png", size: 1, name: "synthetic.png",
            disposition: .inline, contentId: "background"
        )
        let annotatedBody = try #require(await processor.appendDataCIDAttributeToImages(body: body, attachments: [attachment]))
        let renderedBody = try #require(await processor.injectImagesInBody(
            body: annotatedBody,
            attachments: [attachment][...],
            base64Images: [ImageBase64AndMime("AQ==", "image/png")]
        ))
        let renderedDocument = try await SwiftSoup.parse(renderedBody)
        let table = try #require(try await renderedDocument.select("table").first())
        let cell = try #require(try await renderedDocument.select("td").first())
        #expect(try table.attr("background") == "data:image/png;base64,AQ==")
        #expect(try table.attr("data-cid") == "background")
        #expect(InlineImageReference.restoredAttribute(of: table) == "background")
        #expect(try cell.attr("background") == "cid:background-cell")
    }

    @Test("Cancelled injection returns the original body instead of a truncated one")
    func cancelledInjectionKeepsBody() async throws {
        let body = "<p>text</p><img src=\"cid:logo\">"
        let attachment = Attachment(
            partId: "1", mimeType: "image/png", size: 1, name: "synthetic.png",
            disposition: .inline, contentId: "logo"
        )
        let task = Task {
            while !Task.isCancelled {
                await Task.yield()
            }
            return await BodyImageProcessor().injectImagesInBody(
                body: body,
                attachments: [attachment][...],
                base64Images: [ImageBase64AndMime("AQ==", "image/png")]
            )
        }
        task.cancel()

        #expect(await task.value == body)
    }

    @Test("Cancelled classification throws instead of returning a partial set")
    func cancelledClassificationThrows() async throws {
        let task = Task {
            while !Task.isCancelled {
                await Task.yield()
            }
            return try await MailboxManager.inlineImageContentIds(in: "<img src=\"cid:logo\">")
        }
        task.cancel()

        await #expect(throws: CancellationError.self) {
            try await task.value
        }
    }

    @Test("An empty body does not hide attachments")
    func emptyBody() async throws {
        let contentIds = try await SwiftSoupUtils(fromHTML: "").extractInlineImageContentIds()
        #expect(!isInline("logo", contentIds: contentIds))
    }

    private func isInline(
        _ contentId: String?,
        disposition: AttachmentDisposition = .inline,
        contentIds: Set<String>
    ) -> Bool {
        let attachment = Attachment(
            partId: "1",
            mimeType: "image/png",
            size: 1,
            name: "synthetic.png",
            disposition: disposition,
            contentId: contentId
        )
        return MailboxManager.isAttachmentInline(for: attachment, inlineImageContentIds: contentIds)
    }
}
