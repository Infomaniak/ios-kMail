/*
 Infomaniak Mail - iOS App
 Copyright (C) 2024 Infomaniak Network SA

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
import OSLog
import SwiftSoup
import UIKit

public typealias ImageBase64AndMime = (imageEncoded: String, mimeType: String)

public struct BodyImageProcessor {
    private let bodyImageMutator = BodyImageMutator()

    public init() {}

    /// Download and encode all images for the current chunk in parallel.
    public func fetchBase64Images(
        _ attachments: ArraySlice<Attachment>,
        mailboxManager: MailboxManager
    ) async -> [ImageBase64AndMime?] {
        // Force a fixed max concurrency to be a nice citizen to the network.
        let base64Images: [ImageBase64AndMime?] = await attachments
            .concurrentMap(customConcurrency: Constants.concurrentNetworkCalls) { attachment in
                do {
                    let attachmentData = try await mailboxManager.attachmentData(attachment, progressObserver: nil)

                    // Skip compression on non static images types or already heic sources
                    guard attachment.mimeType.contains("jpg")
                        || attachment.mimeType.contains("jpeg")
                        || attachment.mimeType.contains("png") else {
                        let base64String = attachmentData.base64EncodedString()
                        return ImageBase64AndMime(base64String, attachment.mimeType)
                    }

                    // Skip compression with lockdown mode enables as images can glitch
                    let isLockdownModeEnabled = (UserDefaults.standard.object(forKey: "LDMGlobalEnabled") as? Bool) ?? false
                    guard !isLockdownModeEnabled else {
                        let base64String = attachmentData.base64EncodedString()
                        return ImageBase64AndMime(base64String, attachment.mimeType)
                    }

                    return compressedBase64ImageAndMime(
                        attachmentData: attachmentData,
                        attachmentMime: attachment.mimeType
                    )
                } catch {
                    Logger.general.error("Error \(error) : Failed to fetch data  for attachment: \(attachment)")
                    return nil
                }
            }

        assert(base64Images.count == attachments.count, "Arrays count should match")
        return base64Images
    }

    /// Try to compress the attachment with the best matched algorithm. Trade CPU cycles to reduce render time and memory usage.
    private func compressedBase64ImageAndMime(attachmentData: Data, attachmentMime: String) -> ImageBase64AndMime {
        guard #available(iOS 17.0, *) else {
            let base64String = attachmentData.base64EncodedString()
            return ImageBase64AndMime(base64String, attachmentMime)
        }

        // On iOS17 Safari and iOS has support for heic. Quality is unchanged. Size is halved.
        let image = UIImage(data: attachmentData)
        guard let imageCompressed = image?.heicData(), imageCompressed.count < attachmentData.count else {
            let base64String = attachmentData.base64EncodedString()
            return ImageBase64AndMime(base64String, attachmentMime)
        }

        let base64String = imageCompressed.base64EncodedString()
        return ImageBase64AndMime(base64String, "image/heic")
    }

    /// Inject base64 images in a body
    public func injectImagesInBody(
        body: String?,
        attachments: ArraySlice<Attachment>,
        base64Images: [ImageBase64AndMime?]
    ) async -> String? {
        guard let body, !body.isEmpty else {
            return nil
        }

        do {
            let document = try await SwiftSoup.parse(body)
            let images = try await document.select("img[src]")
            for (index, attachment) in attachments.enumerated() {
                guard !Task.isCancelled else {
                    break
                }

                guard let contentId = attachment.contentId,
                      let base64Image = base64Images[safe: index] as? ImageBase64AndMime else {
                    continue
                }

                try bodyImageMutator.replaceContentIdForBase64Image(
                    in: images,
                    contentId: contentId,
                    mimeType: base64Image.mimeType,
                    contentBase64Encoded: base64Image.imageEncoded
                )
            }
            return try document.outerHtml()
        } catch {
            Logger.general.error("Failed to inject inline images")
            return nil
        }
    }

    public func appendDataCIDAttributeToImages(body: String?, attachments: [Attachment]) async -> String? {
        guard let body, !body.isEmpty else {
            return nil
        }

        guard let htmlBody = try? await SwiftSoup.parse(body),
              let imageElements = try? await htmlBody.select("img[src]") else {
            return nil
        }

        for imageElement in imageElements.array() {
            guard let src = try? imageElement.attr("src"),
                  let contentId = SwiftSoupUtils.inlineImageContentId(from: src) else { continue }
            guard attachments.contains(where: { $0.contentId == contentId }) else { continue }

            _ = try? imageElement.attr("data-cid", contentId)
        }

        guard let updatedBody = try? htmlBody.outerHtml() else {
            return nil
        }
        return updatedBody
    }
}

struct BodyImageMutator {
    func replaceContentIdForBase64Image(
        in images: Elements,
        contentId: String,
        mimeType: String,
        contentBase64Encoded: String
    ) throws {
        for image in images {
            let source = try image.attr("src")
            guard SwiftSoupUtils.inlineImageContentId(from: source) == contentId else { continue }
            try image.attr("src", "data:\(mimeType);base64,\(contentBase64Encoded)")
        }
    }
}
