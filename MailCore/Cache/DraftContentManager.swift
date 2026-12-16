/*
 Infomaniak Mail - iOS App
 Copyright (C) 2023 Infomaniak Network SA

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

import Combine
import Foundation
import MailResources
import OSLog
import RealmSwift
import Sentry
import SwiftSoup

enum SignatureMatch: Int, Comparable {
    case exactMatchDefault = 3
    case exactMatch = 2
    case emailMatchDefault = 1
    case emailMatch = 0

    static func < (lhs: SignatureMatch, rhs: SignatureMatch) -> Bool {
        return lhs.rawValue < rhs.rawValue
    }
}

public class DraftContentManager: ObservableObject {
    struct CompleteDraftResult {
        let body: String
        let attachments: [Attachment]
        let shouldAddSignatureText: Bool
    }

    private let draftLocalUUID: String
    private let messageReply: MessageReply?
    private let mailboxManager: MailboxManager
    private var draftContentObservation: AnyCancellable?

    @Published public var draftContent = ""

    public init(draftLocalUUID: String, messageReply: MessageReply?, mailboxManager: MailboxManager) {
        self.draftLocalUUID = draftLocalUUID
        self.messageReply = messageReply
        self.mailboxManager = mailboxManager
    }

    public func startObservingDraft() {
        draftContentObservation = _draftContent
            .projectedValue
            .throttle(for: .milliseconds(1000), scheduler: DispatchQueue.global(qos: .userInitiated), latest: true)
            .sink { [weak self] newBody in
                Task {
                    await self?.saveDraftBody(newBody: newBody)
                }
            }
    }

    public func refreshFromExternalEvent() async {
        guard let refreshedBody = mailboxManager.fetchObject(ofType: Draft.self, forPrimaryKey: draftLocalUUID)?.body else {
            return
        }

        await Task { @MainActor in
            draftContent = refreshedBody
        }.value
    }

    private func saveDraftBody(newBody: String) async {
        do {
            let bodyWithoutAttachments = await replaceBase64ImageForContentId(body: newBody)
            try mailboxManager.writeTransaction { realm in
                guard let liveDraft = realm.object(ofType: Draft.self, forPrimaryKey: draftLocalUUID) else {
                    throw MailError.unknownError
                }

                liveDraft.body = bodyWithoutAttachments ?? newBody
            }
        } catch {
            Logger.general.error("Error saving draft body \(error)")
        }
    }

    public func saveCurrentDraftBody() async {
        await saveDraftBody(newBody: draftContent)
    }
}

// MARK: - Load data

extension DraftContentManager {
    private func loadCompleteDraftBody(incompleteDraft: Draft) async throws -> CompleteDraftResult {
        var completeDraftBody: String
        var attachments = [Attachment]()
        let shouldAddSignatureText: Bool

        if let messageReply {
            // New draft created either with reply, forward or reaction
            async let completeDraftReplyingBody = try await loadReplyingMessageAndFormat(
                messageReply.frozenMessage,
                replyMode: messageReply.replyMode
            )
            async let replyingAttachments = try await loadReplyingAttachments(
                message: messageReply.frozenMessage,
                replyMode: messageReply.replyMode
            )

            attachments = try await replyingAttachments
            var replyingBody = try await completeDraftReplyingBody

            if !incompleteDraft.body.isEmpty {
                replyingBody = "<p>\(incompleteDraft.body.withNewLineIntoHTML)</p>\(replyingBody)"
            }

            completeDraftBody = replyingBody

            if incompleteDraft.isReaction {
                completeDraftBody = "\(Draft.reactionPlaceholder)\(completeDraftBody)"
                shouldAddSignatureText = false
            } else {
                shouldAddSignatureText = true
            }
        } else if incompleteDraft.isLoadedRemotely {
            // Draft loaded remotely
            completeDraftBody = try await loadCompleteDraftIfNeeded(incompleteDraft: incompleteDraft)
            shouldAddSignatureText = false
        } else if !incompleteDraft.remoteUUID.isEmpty {
            // Draft loaded remotely but we have it locally
            completeDraftBody = incompleteDraft.body
            shouldAddSignatureText = false
        } else {
            // New draft
            completeDraftBody = ""
            shouldAddSignatureText = true
        }

        return CompleteDraftResult(
            body: completeDraftBody,
            attachments: attachments,
            shouldAddSignatureText: shouldAddSignatureText
        )
    }

    private func loadReplyingMessage(_ message: Message) async throws -> Message {
        if !message.fullyDownloaded {
            try await mailboxManager.message(message: message)
        }

        guard let freshMessage = message.thaw() else { throw MailError.unknownError }
        freshMessage.realm?.refresh()
        return freshMessage
    }

    private func loadReplyingMessageAndFormat(_ message: Message, replyMode: ReplyMode) async throws -> String {
        let replyingMessage = try await loadReplyingMessage(message)
        return try await formatReplyingBody(of: replyingMessage, replyingMode: replyMode)
    }

    private func loadReplyingAttachments(message: Message, replyMode: ReplyMode) async throws -> [Attachment] {
        guard replyMode == .forward else { return [] }
        return try await mailboxManager.apiFetcher.attachmentsToForward(
            mailbox: mailboxManager.mailbox,
            message: message
        ).attachments
    }

    private func loadCompleteDraftIfNeeded(incompleteDraft: Draft) async throws -> String {
        guard let associatedMessage = mailboxManager.fetchObject(ofType: Message.self,
                                                                 forPrimaryKey: incompleteDraft.messageUid)?
            .freeze()
        else { throw MailError.localMessageNotFound }

        let remoteDraft = try await mailboxManager.loadRemotely(fromMessage: associatedMessage, incompleteDraft: incompleteDraft)

        return remoteDraft.body
    }
}

// MARK: - Handle inline attachements

public extension DraftContentManager {
    func replaceInlineAttachments() async {
        guard let draft = try? getFrozenDraft(draftPrimaryKey: draftLocalUUID) else { return }

        let attachmentsArray = draft.attachments.filter { $0.contentId != nil && $0.contentId?.isEmpty == false }.toArray()
        guard !attachmentsArray.isEmpty else {
            return
        }

        let bodyImageProcessor = BodyImageProcessor()

        guard let bodyWithCIDAttributes = await bodyImageProcessor.appendDataCIDAttributeToImages(
            body: draft.body,
            attachments: attachmentsArray
        ) else { return }

        await Task { @MainActor in
            self.draftContent = bodyWithCIDAttributes
        }.value

        let chunks = attachmentsArray.chunks(ofCount: Constants.inlineAttachmentBatchSize)
        for attachments in chunks {
            let base64attachments = await bodyImageProcessor.fetchBase64Images(
                attachments,
                mailboxManager: mailboxManager
            )

            let updatedBody = await bodyImageProcessor.injectImagesInBody(
                body: draftContent,
                attachments: attachments,
                base64Images: base64attachments
            )

            guard let updatedBody, !updatedBody.isEmpty else { return }
            await Task { @MainActor in
                self.draftContent = updatedBody
            }.value
        }
    }

    private func replaceBase64ImageForContentId(body: String?) async -> String? {
        guard let body, !body.isEmpty else {
            return nil
        }

        let htmlBody = try? await SwiftSoup.parse(body)

        let attachments = try? await htmlBody?.select("[data-cid]")

        guard let attachments, !attachments.isEmpty else {
            return body
        }

        for attachment in attachments {
            guard let contentId = try? attachment.attr("data-cid") else { continue }

            let attribute = InlineImageReference.restoredAttribute(of: attachment)
            _ = try? attachment.removeAttr(attribute)
            _ = try? attachment.attr(attribute, "cid:\(contentId)")
            _ = try? attachment.removeAttr("data-cid")
        }

        return try? htmlBody?.outerHtml()
    }
}

// MARK: - Write draft

public extension DraftContentManager {
    func prepareCompleteDraft(incompleteDraft: Draft) async throws -> Signature? {
        async let draftBodyResult = try await loadCompleteDraftBody(incompleteDraft: incompleteDraft)
        async let signature = await loadMostFittingSignature(draftPrimaryKey: incompleteDraft.localUUID)

        let currentBody = try await draftBodyResult.body
        let cleanedBody = try await SwiftSoupUtils(fromHTML: currentBody).cleanBody()
        let cleanedHTML = try cleanedBody.body()?.html()

        try await writeCompleteDraft(
            completeBody: cleanedHTML ?? currentBody,
            signature: signature,
            shouldAddSignatureText: draftBodyResult.shouldAddSignatureText,
            attachments: draftBodyResult.attachments,
            draftPrimaryKey: incompleteDraft.localUUID
        )

        return await signature
    }

    func replaceContent(subject: String? = nil, body: String, draftPrimaryKey: String) async {
        guard let draft = try? getFrozenDraft(draftPrimaryKey: draftPrimaryKey) else { return }
        guard let document = try? await SwiftSoup.parse(draft.body),
              let cleanedDocument = try? await SwiftSoupUtils(document: document).cleanBody() else { return }

        var extractedElements = ""
        for itemToExtract in Draft.appendedHTMLElements {
            if let element = try? await SwiftSoupUtils(document: cleanedDocument).extractHTML(".\(itemToExtract)") {
                extractedElements.append(element)
            }
        }

        let updatedDraftBody = "<p>\(body.withNewLineIntoHTML)</p>\(extractedElements)"
        try? mailboxManager.writeTransaction { realm in
            guard let liveDraft = realm.object(ofType: Draft.self, forPrimaryKey: draft.localUUID) else {
                return
            }

            if let subject {
                liveDraft.subject = subject
            }
            liveDraft.body = updatedDraftBody
        }

        await Task { @MainActor in
            self.draftContent = updatedDraftBody
        }.value
    }

    private func writeCompleteDraft(
        completeBody: String,
        signature: Signature?,
        shouldAddSignatureText: Bool,
        attachments: [Attachment],
        draftPrimaryKey: String
    ) async throws {
        var updatedDraftBody: String?
        try mailboxManager.writeTransaction { writableRealm in
            guard let liveIncompleteDraft = getLiveDraft(realm: writableRealm, draftPrimaryKey: draftPrimaryKey) else {
                return
            }

            if let signature, liveIncompleteDraft.identityId == nil || liveIncompleteDraft.identityId?.isEmpty == true {
                liveIncompleteDraft.identityId = "\(signature.id)"
                if shouldAddSignatureText {
                    liveIncompleteDraft.rawSignature = signature.content
                    liveIncompleteDraft.body = signature.appendSignature(to: completeBody)
                } else {
                    liveIncompleteDraft.body = completeBody
                }
            } else {
                liveIncompleteDraft.body = completeBody
            }

            for attachment in attachments {
                liveIncompleteDraft.attachments.append(attachment)
            }

            liveIncompleteDraft.ackRequest = UserDefaults.shared.acknowledgement

            updatedDraftBody = liveIncompleteDraft.body
        }

        guard let updatedDraftBody else {
            throw MailError.unknownError
        }

        await Task { @MainActor in
            self.draftContent = updatedDraftBody
        }.value
    }
}

// MARK: - Reply and Forward quotes

extension DraftContentManager {
    private func formatReplyingBody(of message: Message, replyingMode: ReplyMode) async throws -> String {
        let content: String
        switch replyingMode {
        case .reply, .replyAll:
            content = try await formatReply(message: message)
        case .forward:
            content = try await formatForward(message: message)
        }

        return "\(Constants.editorFirstLines)\(content)"
    }

    private func formatReply(message: Message) async throws -> String {
        guard let root = try await SwiftSoupUtils(fromHTMLFragment: Constants.replyRoot).extractParentElement() else { return "" }

        try appendTextLine(
            to: root,
            text: MailResourcesStrings.Localizable.messageReplyHeader(
                Constants.localizedDate(message.date),
                message.formattedFrom
            )
        )
        try await appendBlockquote(to: root) { blockquote in
            try await appendReplyingBody(to: blockquote, message: message)
        }

        return try root.outerHtml()
    }

    private func formatForward(message: Message) async throws -> String {
        guard let root = try await SwiftSoupUtils(fromHTMLFragment: Constants.forwardRoot).extractParentElement()
        else { return "" }

        try appendTextLine(to: root, text: "---------- \(MailResourcesStrings.Localizable.messageForwardHeader) ----------")
        try appendTextLine(to: root, text: "\(MailResourcesStrings.Localizable.fromTitle) \(message.formattedFrom)")
        try appendTextLine(
            to: root,
            text: "\(MailResourcesStrings.Localizable.dateTitle) \(Constants.localizedDate(message.date))"
        )
        try appendTextLine(to: root, text: "\(MailResourcesStrings.Localizable.subjectTitle) \(message.formattedSubject)")
        try appendRecipientLine(to: root, title: MailResourcesStrings.Localizable.toTitle, recipients: message.to)
        try appendRecipientLine(to: root, title: MailResourcesStrings.Localizable.ccTitle, recipients: message.cc)
        try appendTextLine(to: root, text: "")
        try appendTextLine(to: root, text: "")
        try await appendReplyingBody(to: root, message: message)

        return try root.outerHtml()
    }

    private func appendTextLine(to element: Element, text: String) throws {
        let div = try element.appendElement("div")
        try div.text(text)
    }

    private func appendRecipientLine(to element: Element, title: String, recipients: List<Recipient>) throws {
        guard !recipients.isEmpty else { return }
        let formattedList = ListFormatter.localizedString(byJoining: recipients.map(\.htmlDescription))
        try appendTextLine(to: element, text: "\(title) \(formattedList)")
    }

    private func appendBlockquote(to element: Element, completion: (Element) async throws -> Void) async throws {
        let blockquote = try element.appendElement("blockquote")
        try await completion(blockquote)
    }

    private func appendReplyingBody(to element: Element, message: Message) async throws {
        guard let replyingBody = try await extractHTMLFromReplyingBody(of: message) else { return }
        try element.append(replyingBody)
    }

    private func extractHTMLFromReplyingBody(of message: Message) async throws -> String? {
        guard let value = message.body?.value else { return nil }

        guard message.body?.type != .textPlain else {
            return try await MessageWebViewUtils.createHTMLForPlainText(text: value)
        }

        let document = try await SwiftSoup.parse(value)
        guard let head = document.head(), let body = document.body() else { return nil }

        let styleElementsFromHead = try head.getElementsByTag("style").array()
        try body.insertChildren(0, styleElementsFromHead)

        let scopeClass = Constants.scopedStyleHTMLClassPrefix + String(format: "%016llx", UInt64.random(in: .min ... .max))
        try scopeStyles(of: body, with: ".\(scopeClass)")

        return try "<div class=\"\(scopeClass)\">\(body.html())</div>"
    }

    private func scopeStyles(of element: Element, with scopeSelector: String) throws {
        let scoper = CSSScoper(scopeSelector: scopeSelector)
        for style in try element.getElementsByTag("style").array() {
            let type = try style.attr("type").lowercased()
            let css = scoper.scope(style.data())

            guard (type.isEmpty || type == "text/css") && !css.isEmpty else {
                try style.remove()
                continue
            }

            style.empty()
            try style.appendChild(DataNode(Array(css.utf8), []))
        }
    }
}

// MARK: - Signatures

extension DraftContentManager {
    public func updateSignature(with newSignature: Signature?, draftPrimaryKey: String) {
        do {
            let liveIncompleteDraft = try getLiveDraft(draftPrimaryKey: draftPrimaryKey)

            let parsedMessage = try SwiftSoup.parse(liveIncompleteDraft.body)
            // If we find the previous signature, we replace it with the new one
            // otherwise we append the signature at the end of the document
            if let foundSignatureDiv = try parsedMessage.select(".\(Constants.signatureHTMLClass)").first {
                if let newSignature {
                    try foundSignatureDiv.html(newSignature.content)
                } else {
                    try foundSignatureDiv.remove()
                }
            } else if let body = parsedMessage.body(), let newSignature {
                let signatureDiv = try body.appendElement("div")
                try signatureDiv.addClass(Constants.signatureHTMLClass)
                try signatureDiv.html(newSignature.content)
            }

            let updatedDraftContent = try parsedMessage.outerHtml()
            try mailboxManager.writeTransaction { _ in
                var identityId: String?
                if let newSignature {
                    identityId = "\(newSignature.id)"
                }
                // Keep up to date the rawSignature
                liveIncompleteDraft.rawSignature = newSignature?.content
                liveIncompleteDraft.identityId = identityId
                liveIncompleteDraft.body = draftContent
            }

            Task { @MainActor in
                self.draftContent = updatedDraftContent
            }
        } catch {
            Logger.general.error("An error occurred while transforming the DOM of the draft: \(error)")
        }
    }

    /// Load best signature from local DB
    private func loadMostFittingSignature(draftPrimaryKey: String) async -> Signature? {
        let storedSignatures = mailboxManager.getStoredSignatures()
        let defaultSignature = getDefaultSignature(userSignatures: storedSignatures)

        // If draft already has an identity, return corresponding signature
        if let storedDraft = mailboxManager.fetchObject(ofType: Draft.self, forPrimaryKey: draftPrimaryKey),
           // incompleteDraft.localUUID),
           let identityId = storedDraft.identityId {
            return getSignature(for: identityId, userSignatures: storedSignatures) ?? defaultSignature
        }

        // If draft is a new message or a forward, use default signature
        guard let messageReply, messageReply.isReplying else {
            return defaultSignature
        }

        return guessMostFittingSignature(userSignatures: storedSignatures, defaultSignature: defaultSignature)
    }

    private func getSignature(for identity: String, userSignatures: [Signature]) -> Signature? {
        return userSignatures.first { identity == "\($0.id)" }?.freezeIfNeeded()
    }

    private func getDefaultSignature(userSignatures: [Signature]) -> Signature? {
        let isReply = messageReply?.isReplying ?? false

        let defaultSignature = isReply ? userSignatures.defaultReplySignature : userSignatures.defaultSignature
        return defaultSignature?.freezeIfNeeded()
    }

    private func guessMostFittingSignature(userSignatures: [Signature], defaultSignature: Signature?) -> Signature? {
        guard let previousMessage = messageReply?.frozenMessage else { return defaultSignature }

        let signaturesGroupedByEmail = Dictionary(grouping: userSignatures, by: \.senderEmail)
        let recipientsFieldsToCheck = [\Message.to, \Message.from, \Message.cc]
        for field in recipientsFieldsToCheck {
            if let signature = findSignatureInRecipients(
                recipients: previousMessage[keyPath: field],
                signaturesGroupedByEmail: signaturesGroupedByEmail
            ) {
                return signature.freezeIfNeeded()
            }
        }

        return defaultSignature
    }

    private func findSignatureInRecipients(recipients: List<Recipient>,
                                           signaturesGroupedByEmail: [String: [Signature]]) -> Signature? {
        let matchingEmailRecipients = recipients.filter { signaturesGroupedByEmail[$0.email] != nil }.toArray()
        guard !matchingEmailRecipients.isEmpty else { return nil }

        var bestSignature: Signature?
        var bestMatchingScore: SignatureMatch?

        for recipient in matchingEmailRecipients {
            guard let signatures = signaturesGroupedByEmail[recipient.email],
                  let (signature, computedScore) = computeScore(for: signatures, recipient: recipient) else { continue }

            if computedScore == .exactMatchDefault {
                return signature
            }

            if bestMatchingScore == nil || computedScore > bestMatchingScore! {
                bestMatchingScore = computedScore
                bestSignature = signature
            }
        }

        return bestSignature
    }

    private func computeScore(for signatures: [Signature], recipient: Recipient) -> (Signature, SignatureMatch)? {
        var bestResult: (Signature, SignatureMatch)?

        for signature in signatures {
            let computedScore = computeScore(for: signature, recipient: recipient)
            if computedScore == .exactMatchDefault {
                return (signature, computedScore)
            }

            if bestResult == nil || computedScore > bestResult!.1 {
                bestResult = (signature, computedScore)
            }
        }

        return bestResult
    }

    private func computeScore(for signature: Signature, recipient: Recipient) -> SignatureMatch {
        let isExactMatch = signature.senderName == recipient.name
        let isDefault = signature.isDefault

        if isExactMatch {
            return isDefault ? .exactMatchDefault : .exactMatch
        }
        return isDefault ? .emailMatchDefault : .emailMatch
    }
}

// MARK: - Helpers

extension DraftContentManager {
    public func getReplyingBody() async throws -> Body? {
        guard let messageReply else { return nil }
        return try await loadReplyingMessage(messageReply.frozenMessage).body?.freezeIfNeeded()
    }

    private func getLiveDraft(realm: Realm, draftPrimaryKey: String) -> Draft? {
        guard let liveDraft = realm.object(ofType: Draft.self, forPrimaryKey: draftPrimaryKey) else {
            return nil
        }
        return liveDraft
    }

    private func getLiveDraft(draftPrimaryKey: String) throws -> Draft {
        guard let liveDraft = mailboxManager.fetchObject(ofType: Draft.self, forPrimaryKey: draftPrimaryKey) else {
            throw MailError.unknownError
        }
        return liveDraft
    }

    private func getFrozenDraft(draftPrimaryKey: String) throws -> Draft {
        return try getLiveDraft(draftPrimaryKey: draftPrimaryKey).freezeIfNeeded()
    }
}
