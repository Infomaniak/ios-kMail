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

    @Test("CID extraction decodes HTML entities but not URL percent escapes")
    func followsRendererDecoding() async throws {
        let body = """
        <IMG SRC='cid:logo&amp;banner'>
        <img src=cid:logo%40example.com>
        <img src="cid:Logo">
        <img src="cid:">
        """
        let contentIds = try await SwiftSoupUtils(fromHTML: body).extractInlineImageContentIds()

        #expect(contentIds == ["logo&banner", "logo%40example.com", "Logo"])
        #expect(isInline("logo&banner", contentIds: contentIds))
        #expect(isInline("logo%40example.com", contentIds: contentIds))
        #expect(!isInline("logo@example.com", contentIds: contentIds))
        #expect(!isInline("logo", contentIds: contentIds))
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
