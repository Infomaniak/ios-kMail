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

import DesignSystem
import IKSnackbar
import InfomaniakCore
import InfomaniakCoreCommonUI
import InfomaniakCoreSwiftUI
import InfomaniakDI
import InfomaniakRichHTMLEditor
import KSuite
import MailCore
import MailCoreUI
import MailResources
import RealmSwift
import SwiftModalPresentation
import SwiftRegex
import SwiftUI
import UniformTypeIdentifiers
@_spi(Advanced) import SwiftUIIntrospect

enum ComposeViewFieldType: Hashable {
    case from, to, cc, bcc, subject, editor, autocomplete
    case chip(Int, Recipient)

    var title: String {
        switch self {
        case .from:
            return MailResourcesStrings.Localizable.fromTitle
        case .to:
            return MailResourcesStrings.Localizable.toTitle
        case .cc:
            return MailResourcesStrings.Localizable.ccTitle
        case .bcc:
            return MailResourcesStrings.Localizable.bccTitle
        case .subject:
            return MailResourcesStrings.Localizable.subjectTitle
        case .editor:
            return "editor"
        case .chip:
            return "Recipient Chip"
        case .autocomplete:
            return "autocomplete"
        }
    }
}

class EditorBox {
    weak var editor: RichHTMLEditorView?
}

struct ComposeMessageView: View {
    @InjectService private var platformDetector: PlatformDetectable
    @LazyInjectService private var matomo: MatomoUtils
    @LazyInjectService private var draftManager: DraftManager
    @LazyInjectService private var snackbarPresenter: IKSnackBarPresentable
    @LazyInjectService private var reviewManager: ReviewManageable

    @Environment(\.dismiss) private var dismiss
    @Environment(\.currentUser) private var currentUser
    @Environment(\.dismissModal) private var dismissModal
    @EnvironmentObject private var mainViewState: MainViewState

    @State private var isLoadingContent = true
    @State private var isSyncingDrafts = false
    @ModalState(context: ContextKeys.compose) private var isShowingCancelAttachmentsDialog = false
    @ModalState(context: ContextKeys.compose) private var isShowingEmptySubjectDialog = false
    @ModalState(context: ContextKeys.compose) private var isShowingAttachmentsReminderDialog = false
    @State private var autocompletionType: ComposeViewFieldType?
    @State private var currentSignature: Signature?
    @State private var initialAttachments = [Attachable]()
    @State private var isShowingSchedulePanel = false
    @State private var isShowingMyKSuitePanel = false
    @State private var isShowingKSuiteProPanel = false
    @State private var isShowingMailPremiumPanel = false

    @State private var isShowingEncryptStatePanel = false

    @State private var isShowingMailTemplatePanel = false

    @State private var editorFrame: CGRect?

    @State private var selectedText = ""

    @State private var mentionQuery = ""
    @State private var mentionSuggestions = [Recipient]()
    @State private var editorBox = EditorBox()

    @ObservedResults(MailTemplate.self) private var templates

    @StateObject private var draftContentManager: DraftContentManager
    @StateObject private var attachmentsManager: AttachmentsManager
    @StateObject private var aiModel: AIModel
    @StateObject private var textAttributes = TextAttributes()

    @FocusState private var focusedField: ComposeViewFieldType?

    @ObservedRealmObject private var draft: Draft

    private let messageReply: MessageReply?
    private let mailboxManager: MailboxManager
    private let htmlAttachments: [HTMLAttachable]
    private let draftLocalUUID: String

    private var canSendEmails: Bool {
        mailboxManager.mailbox.permissions?.canSendEmails ?? true
    }

    private var isSendButtonDisabled: Bool {
        let encryptionReady = (draft.encrypted && draft.encryptionPassword.isEmpty) ? draft.allRecipients
            .allSatisfy { $0.canAutoEncrypt } : true
        return !canSendEmails || draft.recipientsAreEmpty || !attachmentsManager.allAttachmentsUploaded || !encryptionReady
    }

    private var isScheduleSendButtonDisabled: Bool {
        return !canSendEmails || draft.recipientsAreEmpty || !attachmentsManager.allAttachmentsUploaded || isSyncingDrafts
    }

    private var isMailboxOverQuota: Bool {
        let mailbox = mailboxManager.mailbox
        let mailboxIsFull = mailbox.quotas?.progression ?? 0 >= 1
        if mailboxIsFull,
           let pack = mailbox.pack,
           pack == .myKSuiteFree || pack == .kSuiteFree || pack == .starterPack {
            return true
        }

        return false
    }

    private var isShowingEditor: Bool {
        return autocompletionType == nil && !isLoadingContent
    }

    private var aliases: [String] {
        return mailboxManager.mailbox.aliases.toArray()
    }

    // MARK: - Init

    init(
        draft: Draft,
        mailboxManager: MailboxManager,
        messageReply: MessageReply? = nil,
        attachments: [Attachable] = [],
        htmlAttachments: [HTMLAttachable] = []
    ) {
        self.messageReply = messageReply
        self.htmlAttachments = htmlAttachments
        draftLocalUUID = draft.localUUID

        _draft = ObservedRealmObject(wrappedValue: draft)

        _draftContentManager = StateObject(wrappedValue: DraftContentManager(
            draftLocalUUID: draft.localUUID,
            messageReply: messageReply,
            mailboxManager: mailboxManager
        ))

        self.mailboxManager = mailboxManager
        _attachmentsManager = StateObject(wrappedValue: AttachmentsManager(draftLocalUUID: draft.localUUID,
                                                                           mailboxManager: mailboxManager))
        _initialAttachments = State(wrappedValue: attachments)

        _aiModel = StateObject(wrappedValue: AIModel(
            mailboxManager: mailboxManager,
            draft: draft,
            isReplying: messageReply?.isReplying == true
        ))
    }

    // MARK: - View

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ComposeMessageHeaderView(
                    draft: draft,
                    focusedField: _focusedField,
                    autocompletionType: $autocompletionType,
                    currentSignature: $currentSignature
                )
                .environment(\.draftEncryption, draft.encrypted ?
                    .encrypted(passwordSecured: !draft.encryptionPassword.isEmpty) :
                    .none)

                if isShowingEditor {
                    ComposeMessageBodyView(
                        textAttributes: textAttributes,
                        focusedField: _focusedField,
                        draftBody: $draftContentManager.draftContent,
                        isShowingAI: $aiModel.isShowingPrompt,
                        selectedText: $selectedText,
                        mentionQuery: $mentionQuery,
                        isShowingMailTemplatePanel: $isShowingMailTemplatePanel,
                        hasTemplates: !templates.isEmpty,
                        draft: draft,
                        aliases: aliases,
                        editorBox: editorBox,
                        messageReply: messageReply
                    )
                    .environmentObject(attachmentsManager)
                    .onGeometryChange(for: CGRect.self) { proxy in
                        proxy.frame(in: .global)
                    } action: { frame in
                        editorFrame = frame
                    }
                }
            }
            .appEntityIdentifierIfAvailable(draft.appEntityIdentifier(mailboxId: mailboxManager.mailboxObjectId))
        }
        .scrollDismissesKeyboard(.interactively)
        .gesture(
            SpatialTapGesture()
                .onEnded { event in
                    guard isShowingEditor, event.location.y >= editorFrame?.maxY ?? 0 else { return }

                    focusedField = .editor
                    #if os(macOS) || targetEnvironment(macCatalyst)
                    _ = editorBox.editor?.becomeFirstResponder()
                    #endif
                }
        )
        .baseComposeMessageToolbar(dismissHandler: didTouchDismiss)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if platformDetector.isMac && mailboxManager.featureFlagsManager.isEnabled(.mailComposeEncrypted) {
                    EncryptionButton(isShowingEncryptStatePanel: $isShowingEncryptStatePanel, draft: draft)
                }
            }

            ToolbarItem(placement: .topBarTrailing) {
                if mailboxManager.featureFlagsManager.isEnabled(.scheduleSendDraft) {
                    Button {
                        if draft.encrypted {
                            snackbarPresenter
                                .show(message: MailResourcesStrings.Localizable.encryptedMessageSnackbarScheduledUnavailable)
                        } else {
                            isShowingSchedulePanel = true
                        }
                    } label: {
                        Label(
                            MailResourcesStrings.Localizable.scheduleSendingTitle,
                            asset: MailResourcesAsset.clockPaperplane.swiftUIImage
                        )
                    }
                    .disabled(isScheduleSendButtonDisabled)
                }
            }

            ToolbarItem(placement: .confirmationAction) {
                Button {
                    trySendingMessage()
                } label: {
                    Label(MailResourcesStrings.Localizable.send, asset: MailResourcesAsset.send.swiftUIImage)
                }
                .disabled(isSendButtonDisabled)
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(alignment: .trailing, spacing: 0) {
                if focusedField == .editor || (platformDetector.isMac && focusedField == nil) {
                    ComposeMessageContactList(
                        mentionQuery: mentionQuery,
                        mentionSuggestions: mentionSuggestions
                    ) { recipient in
                        addMention(for: recipient, query: mentionQuery)
                    }
                }

                if !platformDetector.isMac {
                    EditorMobileToolbarView(
                        textAttributes: textAttributes,
                        isShowingAI: $aiModel.isShowingPrompt,
                        isShowingKSuiteProPanel: $isShowingKSuiteProPanel,
                        isShowingMyKSuitePanel: $isShowingMyKSuitePanel,
                        isShowingMailPremiumPanel: $isShowingMailPremiumPanel,
                        isShowingEncryptStatePanel: $isShowingEncryptStatePanel,
                        isShowingMailTemplatePanel: $isShowingMailTemplatePanel,
                        hasTemplates: !templates.isEmpty,
                        draft: draft,
                        isEditorFocused: focusedField == .editor,
                        selectedText: selectedText
                    )
                    .environmentObject(attachmentsManager)
                }
            }
            .background(MailResourcesAsset.backgroundColor.swiftUIColor)
        }
        .overlay {
            if isLoadingContent || isSyncingDrafts {
                progressView
            }
        }
        .onDrop(of: [.data], isTargeted: nil, perform: handleDrop(of:))
        .safeAreaInset(edge: .bottom) {
            ExternalTagBottomView(externalTag: draft.displayExternalTag(mailboxManager: mailboxManager))
        }
        .task {
            do {
                isLoadingContent = true
                currentSignature = try await draftContentManager.prepareCompleteDraft(incompleteDraft: draft)

                if let euriaReply = messageReply?.euriaReply {
                    await draftContentManager.replaceContent(subject: nil, body: euriaReply, draftPrimaryKey: draft.localUUID)
                }

                await withTaskGroup(of: Void.self) { group in
                    group.addTask {
                        await attachmentsManager.completeUploadedAttachments()
                    }
                    group.addTask {
                        await attachmentsManager.processHTMLAttachments(htmlAttachments, draftContentManager:
                            draftContentManager)
                    }
                }

                aiModel.draftContentManager = draftContentManager
                draftContentManager.startObservingDraft()

                isLoadingContent = false

                await draftContentManager.replaceInlineAttachments()
            } catch {
                snackbarPresenter.show(message: MailError.unknownError.errorDescription ?? "")
                dismissMessageView()
            }
        }
        .task(id: mentionQuery) {
            try? await Task.sleep(for: .milliseconds(200))
            guard !mentionQuery.isEmpty else {
                mentionSuggestions = []
                return
            }

            let query = mentionQuery

            let contacts = await mailboxManager.contactManager.searchAllAutocompletable(
                matching: query,
                fetchLimit: 3,
                shouldTrim: false
            )

            guard !Task.isCancelled, mentionQuery == query else { return }

            let mergedContacts = contacts.compactMap { $0 as? MergedContact }

            mentionSuggestions = mergedContacts.map { Recipient(email: $0.email, name: $0.name).freezeIfNeeded() }
        }
        .onAppear {
            attachmentsManager.importAttachments(
                attachments: initialAttachments,
                draft: draft,
                disposition: AttachmentDisposition.defaultDisposition
            )
            initialAttachments = []

            if mailboxManager.featureFlagsManager.isEnabled(.aiMailComposer)
                && UserDefaults.shared.shouldPresentAIFeature
                && !platformDetector.isRunningUITests {
                aiModel.isShowingDiscovery = true
                return
            }

            switch messageReply?.replyMode {
            case .reply, .replyAll:
                focusedField = .editor
            default:
                focusedField = .to
            }
        }
        .onDisappear {
            draftManager.didCloseDraft(localUUID: draftLocalUUID)

            guard !platformDetector.isMac && !Bundle.main.isExtension else {
                return
            }

            let canShowReview = !Bundle.main.isRunningInTestFlight &&
                !mainViewState.isShowingSetAppAsDefaultDiscovery &&
                !platformDetector.isRunningUITests
            if canShowReview {
                mainViewState.isShowingReviewAlert = reviewManager.shouldRequestReview()
            }

            draftManager.startSyncDraft(
                mailboxManager: mailboxManager,
                showSnackbar: true,
                changeFolderAction: handleSelectedFolderCallback,
                kSuiteUpgradeAction: handleKSuiteUpgradeCallback
            )
        }
        .mailTemplateFloatingPanel(
            isPresented: $isShowingMailTemplatePanel,
            mailboxManager: mailboxManager
        ) { template in
            await insertTemplate(template)
        }
        .confirmationDialog(
            MailResourcesStrings.Localizable.errorCancelAttachmentsUploadInProgress,
            isPresented: $isShowingCancelAttachmentsDialog,
            titleVisibility: .visible
        ) {
            Button(MailResourcesStrings.Localizable.buttonClose, role: .destructive, action: dismissMessageView)
            Button(MailResourcesStrings.Localizable.buttonCancel, role: .cancel) {}
        }
        .confirmationDialog(
            MailResourcesStrings.Localizable.emailWithoutSubjectTitle,
            isPresented: $isShowingEmptySubjectDialog,
            titleVisibility: .visible
        ) {
            Button(MailResourcesStrings.Localizable.buttonContinue) {
                matomo.track(eventWithCategory: .newMessage, name: "sendWithoutSubjectConfirm")
                trySendingMessage(skipSubjectCheck: true)
            }
            Button(MailResourcesStrings.Localizable.buttonCancel, role: .cancel) {}
        } message: {
            Text(MailResourcesStrings.Localizable.emailWithoutSubjectDescription)
        }
        .confirmationDialog(
            MailResourcesStrings.Localizable.attachmentsReminderTitle,
            isPresented: $isShowingAttachmentsReminderDialog,
            titleVisibility: .visible
        ) {
            Button(MailResourcesStrings.Localizable.send) {
                matomo.track(eventWithCategory: .newMessage, name: "sendAnyway")
                trySendingMessage(skipSubjectCheck: true, skipAttachmentsCheck: true)
            }
            Button(MailResourcesStrings.Localizable.buttonCancel, role: .cancel) {}
        } message: {
            Text(MailResourcesStrings.Localizable.attachmentsReminderDescription)
        }
        .mailDiscoveryPresenter(isPresented: $aiModel.isShowingDiscovery) {
            DiscoveryView(item: .aiDiscovery) {
                UserDefaults.shared.shouldPresentAIFeature = false
            } completionHandler: { willShowAIPrompt in
                aiModel.isShowingPrompt = willShowAIPrompt

                if willShowAIPrompt {
                    matomo.track(eventWithCategory: .aiWriter, name: "discoverNow")
                } else {
                    matomo.track(eventWithCategory: .aiWriter, name: "discoverLater")
                }
            }
        }
        .aiPromptPresenter(isPresented: $aiModel.isShowingPrompt) {
            AIPromptView(aiModel: aiModel)
        }
        .mailMyKSuiteFloatingPanel(isPresented: $isShowingMyKSuitePanel, configuration: .mail)
        .kSuitePanel(
            isPresented: $isShowingKSuiteProPanel,
            backgroundColor: MailResourcesAsset.backgroundSecondaryColor.swiftUIColor,
            configuration: .standard,
            isAdmin: mailboxManager.mailbox.ownerOrAdmin
        )
        .mailPremiumPanel(isPresented: $isShowingMailPremiumPanel)
        .sheet(isPresented: $aiModel.isShowingProposition) {
            AIPropositionView(aiModel: aiModel)
        }
        .environmentObject(draftContentManager)
        .matomoView(view: ["ComposeMessage"])
        .scheduleFloatingPanel(
            isPresented: $isShowingSchedulePanel,
            type: .scheduledDraft,
            isUpdating: false,
            initialDate: draft.scheduleDate,
            completionHandler: didScheduleDraft
        )
    }

    private var progressView: some View {
        VStack(spacing: IKPadding.medium) {
            ProgressView()
            if isSyncingDrafts {
                Text(MailResourcesStrings.Localizable.snackbarEmailSending)
                    .textStyle(.bodySecondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(MailResourcesAsset.backgroundColor.swiftUIColor)
    }

    // MARK: - Func

    /// Something to dismiss the view regardless of presentation context
    private func dismissMessageView() {
        dismissModal()
        dismiss()
    }

    private func didTouchDismiss() {
        guard attachmentsManager.allAttachmentsUploaded else {
            isShowingCancelAttachmentsDialog = true
            return
        }

        Task {
            await draftContentManager.saveCurrentDraftBody()
            dismissMessageView()
        }
    }

    private func didScheduleDraft(_ date: Date) {
        if let liveDraft = draft.thaw() {
            try? liveDraft.realm?.write {
                liveDraft.scheduleDate = date
                liveDraft.action = .schedule
            }
        }

        dismissMessageView()
    }

    @MainActor
    private func insertTemplate(_ template: MailTemplate) async {
        guard let webView = editorBox.editor?.webView else { return }

        do {
            let html = try await Self.cleanedHTML(from: template.content)

            let didInsertHTML = try await webView.evaluateJavaScript(.insertHTMLAtCaret(html)) as? Bool
            guard didInsertHTML as? Bool == true else { return }

            if let liveDraft = draft.thaw(), let realm = liveDraft.realm {
                try? realm.write {
                    if liveDraft.subject.isEmpty {
                        liveDraft.subject = template.title
                    }
                }
            }

            isShowingMailTemplatePanel = false
        } catch {
            snackbarPresenter.show(message: MailResourcesStrings.Localizable.unableInsertTemplate)
        }
    }

    @concurrent
    private static func cleanedHTML(from html: String) async throws -> String {
        let cleaned = try await SwiftSoupUtils(fromHTML: html).cleanBody()
        return try cleaned.body()?.html() ?? ""
    }

    private func trySendingMessage(skipSubjectCheck: Bool = false, skipAttachmentsCheck: Bool = false) {
        if draft.encrypted && draft.encryptionPassword.isEmpty && !draft.autoEncryptDisabledRecipients.isEmpty {
            isShowingEncryptStatePanel = true
            return
        }

        guard !draft.subject.isEmpty || skipSubjectCheck else {
            matomo.track(eventWithCategory: .newMessage, name: "sendWithoutSubject")
            isShowingEmptySubjectDialog = true
            return
        }

        let shouldShowAttachmentsAlert = shouldShowAttachmentsReminderAlert(skipAttachmentsCheck: skipAttachmentsCheck)
        if shouldShowAttachmentsAlert {
            isShowingAttachmentsReminderDialog = true
            return
        }

        if isMailboxOverQuota,
           let pack = mailboxManager.mailbox.pack {
            handleMailboxFull(pack: pack)
            return
        }

        markDraftReadyForSend()

        if Bundle.main.isExtension {
            syncDraftBeforeDismissing()
        } else {
            dismissMessageView()

            if !platformDetector.isMac, !platformDetector.isRunningUITests {
                // We should implement a proper router to avoid doing this
                DispatchQueue.main.asyncAfter(deadline: UIConstants.modalCloseDelay) {
                    mainViewState.isShowingSetAppAsDefaultDiscovery = UserDefaults.shared.shouldPresentSetAsDefaultDiscovery
                }
                if !mainViewState.isShowingSetAppAsDefaultDiscovery {
                    mainViewState.easterEgg = EasterEgg.determineEasterEgg(
                        localPack: mailboxManager.mailbox.pack,
                        isStaff: currentUser.value.isStaff ?? false
                    )
                }
            }
        }
    }

    private func shouldShowAttachmentsReminderAlert(skipAttachmentsCheck: Bool) -> Bool {
        guard !skipAttachmentsCheck else {
            return false
        }

        guard draft.attachments.isEmpty else {
            return false
        }

        let cleanBody = (try? SwiftSoupUtils(fromHTML: draft.body).cleanDocumentForAttachmentReminder()) ?? draft.body
        if let matches = Regex(pattern: Constants.attachmentsReminderRegex, options: .caseInsensitive)?.matches(in: cleanBody),
           !matches.isEmpty {
            return true
        }

        return false
    }

    private func markDraftReadyForSend() {
        let sentWithExternals: Bool
        switch draft.displayExternalTag(mailboxManager: mailboxManager) {
        case .one, .many:
            sentWithExternals = true
        case .none:
            sentWithExternals = false
        }
        matomo.trackSendMessage(draft: draft, sentWithExternals: sentWithExternals)

        if let liveDraft = draft.thaw() {
            try? liveDraft.realm?.write {
                liveDraft.action = draft.scheduleDate == nil ? .send : .schedule
            }
        }
    }

    private func syncDraftBeforeDismissing() {
        Task {
            isSyncingDrafts = true
            await draftManager.syncDraft(
                mailboxManager: mailboxManager,
                showSnackbar: false,
                changeFolderAction: handleSelectedFolderCallback,
                kSuiteUpgradeAction: handleKSuiteUpgradeCallback
            )
            dismissMessageView()
            isSyncingDrafts = false
        }
    }

    private func handleMailboxFull(pack: LocalPack) {
        matomo.track(eventWithCategory: .newMessage, name: "trySendingWithMailboxFull")
        Task {
            if let liveDraft = draft.thaw() {
                try? liveDraft.realm?.write {
                    liveDraft.action = .save
                }
            }
        }
        snackbarPresenter.show(
            message: MailResourcesStrings.Localizable.myKSuiteSpaceFullAlert,
            action: IKSnackBar.Action(title: MailResourcesStrings.Localizable.buttonUpgrade) {
                if pack == .kSuiteFree {
                    mainViewState.isShowingKSuiteProUpgrade = true
                    matomo.track(eventWithCategory: .kSuiteProUpgradeBottomSheet, name: "notEnoughStorageUpgrade")
                } else if pack == .myKSuiteFree {
                    mainViewState.isShowingMyKSuiteUpgrade = true
                    matomo.track(eventWithCategory: .myKSuiteUpgradeBottomSheet, name: "notEnoughStorageUpgrade")
                } else if pack == .starterPack {
                    mainViewState.isShowingMailPremiumUpgrade = true
                    matomo.track(eventWithCategory: .mailPremiumUpgradeBottomSheet, name: "notEnoughStorageUpgrade")
                }
            }
        )
    }

    private nonisolated func handleSelectedFolderCallback(to folder: Folder) {
        assert(folder.isFrozen, "Folder should be frozen to be set in MainViewState")
        Task { @MainActor in
            mainViewState.selectedFolder = folder
        }
    }

    private nonisolated func handleKSuiteUpgradeCallback(currentPack: LocalPack) {
        Task { @MainActor in
            if currentPack == .kSuiteFree {
                mainViewState.isShowingKSuiteProUpgrade = true
                matomo.track(eventWithCategory: .kSuiteProUpgradeBottomSheet, name: "dailyLimitReachedUpgrade")
            } else if currentPack == .myKSuiteFree {
                mainViewState.isShowingMyKSuiteUpgrade = true
                matomo.track(eventWithCategory: .myKSuiteUpgradeBottomSheet, name: "dailyLimitReachedUpgrade")
            } else if currentPack == .starterPack {
                mainViewState.isShowingMailPremiumUpgrade = true
                matomo.track(eventWithCategory: .mailPremiumUpgradeBottomSheet, name: "dailyLimitReachedUpgrade")
            }
        }
    }

    private func handleDrop(of itemProviders: [NSItemProvider]) -> Bool {
        attachmentsManager.importAttachments(attachments: itemProviders, draft: draft, disposition: .attachment)
        return true
    }

    private func addMention(for recipient: Recipient, query: String) {
        guard let liveDraft = draft.thaw(),
              let realm = liveDraft.realm else { return }
        try? realm.write {
            if !liveDraft.mentions.contains(recipient.email) {
                liveDraft.mentions.append(recipient.email)
            }

            let alreadyInTo = liveDraft.to.contains { $0.email.lowercased() == recipient.email.lowercased() }
            if !alreadyInTo {
                liveDraft.to.append(recipient)
            }
        }
        Task {
            try? await editorBox.editor?.webView.evaluateJavaScript(.insertMention(
                recipient.email,
                recipient.name,
                query
            ))
        }
        mentionQuery = ""
        matomo.track(eventWithCategory: .newMessage, name: "insertMention")
    }
}

#Preview {
    ComposeMessageView(
        draft: Draft(),
        mailboxManager: PreviewHelper.sampleMailboxManager
    )
    .environmentObject(PreviewHelper.sampleMailboxManager)
}
