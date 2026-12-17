/*
 Infomaniak Mail - iOS App
 Copyright (C) 2025 Infomaniak Network SA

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

import InfomaniakCoreCommonUI
import InfomaniakDI
import MailCore
import MailCoreUI
import MailResources
import SwiftModalPresentation
import SwiftUI

extension View {
    func largeToolbar(frozenThread: Thread) -> some View {
        modifier(LargeToolbarModifier(frozenThread: frozenThread))
    }
}

struct LargeToolbarModifier: ViewModifier {
    @Environment(\.currentUser) private var currentUser

    @EnvironmentObject private var mailboxManager: MailboxManager
    @EnvironmentObject private var actionsManager: ActionsManager
    @EnvironmentObject private var actionsProvider: ActionsProvider

    @ModalState private var reportedForDisplayProblemMessage: Message?
    @ModalState private var reportedForPhishingMessages: [Message]?
    @ModalState private var blockSenderAlert: BlockRecipientAlertState?
    @ModalState private var blockSendersList: BlockRecipientState?
    @ModalState private var messagesToMove: [Message]?
    @ModalState private var destructiveAlert: DestructiveActionAlertState?
    @ModalState private var messagesToSnooze: [Message]?
    @ModalState private var messagesToDownload: [Message]?
    @ModalState private var messageToProcessWithEuria: Message?
    @ModalState private var noReplyAlert: NoReplyAlertState?
    @ModalState private var sharedMailLink: IdentifiableURL?

    private let frozenThread: Thread

    private let isFlagged: Bool
    private let isRead: Bool
    private let isArchive: Bool

    private let frozenFolder: Folder?
    private let frozenMessages: [Message]

    private var flaggedTint: Color {
        if #available(iOS 26.0, *) {
            return isFlagged ? MailResourcesAsset.yellowColor.swiftUIColor : .primary
        } else {
            return isFlagged ? MailResourcesAsset.yellowColor.swiftUIColor : .accentColor
        }
    }

    private var initialSnoozedDate: Date? {
        guard let messagesToSnooze,
              let initialDate = messagesToSnooze.first?.snoozeEndDate,
              messagesToSnooze.allSatisfy({ $0.isSnoozed && $0.snoozeEndDate == initialDate })
        else { return nil }

        return initialDate
    }

    private var moveOrigin: ActionOrigin {
        .toolbarLarge(
            group: .move,
            thread: frozenThread,
            nearestDestructiveAlert: $destructiveAlert,
            nearestNoReplyAlert: $noReplyAlert,
            nearestMessagesToMoveSheet: $messagesToMove,
            nearestBlockSenderAlert: $blockSenderAlert,
            nearestBlockSendersList: $blockSendersList,
            nearestReportedForPhishingMessagesAlert: $reportedForPhishingMessages,
            nearestReportedForDisplayProblemMessageAlert: $reportedForDisplayProblemMessage,
            nearestMessagesToSnooze: $messagesToSnooze,
            messagesToDownload: $messagesToDownload,
            messageToProcessWithEuria: $messageToProcessWithEuria
        )
    }

    private var replyOrigin: ActionOrigin {
        .toolbarLarge(
            group: .reply,
            thread: frozenThread,
            nearestDestructiveAlert: $destructiveAlert,
            nearestMessagesToMoveSheet: $messagesToMove,
            nearestBlockSenderAlert: $blockSenderAlert,
            nearestBlockSendersList: $blockSendersList,
            nearestReportedForPhishingMessagesAlert: $reportedForPhishingMessages,
            nearestReportedForDisplayProblemMessageAlert: $reportedForDisplayProblemMessage,
            nearestMessagesToSnooze: $messagesToSnooze,
            messagesToDownload: $messagesToDownload,
            messageToProcessWithEuria: $messageToProcessWithEuria
        )
    }

    private var reportOrigin: ActionOrigin {
        .toolbarLarge(
            group: .report,
            thread: frozenThread,
            nearestDestructiveAlert: $destructiveAlert,
            nearestMessagesToMoveSheet: $messagesToMove,
            nearestBlockSenderAlert: $blockSenderAlert,
            nearestBlockSendersList: $blockSendersList,
            nearestReportedForPhishingMessagesAlert: $reportedForPhishingMessages,
            nearestReportedForDisplayProblemMessageAlert: $reportedForDisplayProblemMessage,
            nearestMessagesToSnooze: $messagesToSnooze,
            messagesToDownload: $messagesToDownload,
            messageToProcessWithEuria: $messageToProcessWithEuria
        )
    }

    private var otherOrigin: ActionOrigin {
        .toolbarLarge(
            group: .other,
            thread: frozenThread,
            nearestDestructiveAlert: $destructiveAlert,
            nearestMessagesToMoveSheet: $messagesToMove,
            nearestBlockSenderAlert: $blockSenderAlert,
            nearestBlockSendersList: $blockSendersList,
            nearestReportedForPhishingMessagesAlert: $reportedForPhishingMessages,
            nearestReportedForDisplayProblemMessageAlert: $reportedForDisplayProblemMessage,
            nearestMessagesToSnooze: $messagesToSnooze,
            messagesToDownload: $messagesToDownload,
            messageToProcessWithEuria: $messageToProcessWithEuria
        )
    }

    private var moveActions: [Action] {
        return actionsProvider.actionsFor(origin: moveOrigin, messages: frozenMessages)
    }

    private var reportActions: [Action] {
        return actionsProvider.actionsFor(origin: reportOrigin, messages: frozenMessages)
    }

    private var otherActions: [Action] {
        return actionsProvider.actionsFor(origin: otherOrigin, messages: frozenMessages)
    }

    private func getOtherActionTint(action: Action) -> Color? {
        if action == .star || action == .unstar {
            return flaggedTint
        } else {
            return nil
        }
    }

    private func getOtherItemAccessibilityLabel(action: Action) -> String {
        if action == .unstar {
            return MailResourcesStrings.Localizable.actionUnstar
        } else if action == .star {
            return MailResourcesStrings.Localizable.actionStar
        } else {
            return action.title
        }
    }

    init(frozenThread: Thread) {
        self.frozenThread = frozenThread
        isFlagged = frozenThread.flagged
        isRead = frozenThread.messages.allSatisfy { $0.seen }
        isArchive = frozenThread.folder?.role == .archive
        frozenFolder = frozenThread.folder
        frozenMessages = frozenThread.messages.toArray()
    }

    func body(content: Content) -> some View {
        content
            .toolbar(id: "thread.largeToolbar") {
                if !frozenThread.containsOnlyScheduledDrafts {
                    toolbarItemReply()
                    toolbarItemMove()
                    toolbarItemReport()
                    toolbarItemOther()
                    toolbarItemGroups()
                } else {
                    toolbarContainsOnlyScheduledDrafts()
                }
            }
            .toolbarRole(.editor)
            .confirmationDialog(
                destructiveAlert?.title ?? "",
                isPresented: $destructiveAlert.isPresent(),
                titleVisibility: .visible,
                presenting: destructiveAlert
            ) { alert in
                Button(MailResourcesStrings.Localizable.buttonConfirm, role: .destructive) {
                    Task { await alert.confirm() }
                }
                Button(MailResourcesStrings.Localizable.buttonCancel, role: .cancel) {}
            } message: { alert in
                Text(alert.message)
            }
            .sheet(item: $messagesToMove) { messages in
                MoveEmailView(
                    mailboxManager: mailboxManager,
                    movedMessages: messages,
                    originFolder: frozenFolder
                )
                .sheetViewStyle()
            }
            .mailFloatingPanel(item: $blockSendersList,
                               title: MailResourcesStrings.Localizable.blockAnExpeditorTitle) { blockSenderState in
                BlockSenderView(recipientsToMessage: blockSenderState.recipientsToMessage, origin: reportOrigin)
            }
            .confirmationDialog(
                blockSenderAlert?.recipients.blockConfirmationTitle(
                    currentUser: currentUser.value,
                    mailboxManager: mailboxManager
                ) ?? "",
                isPresented: $blockSenderAlert.isPresent(),
                titleVisibility: .visible,
                presenting: blockSenderAlert
            ) { alert in
                Button(MailResourcesStrings.Localizable.buttonBlockAnExpeditor, role: .destructive) {
                    @InjectService var matomo: MatomoUtils
                    matomo.track(eventWithCategory: .blockUserAction, name: "confirmSelectedUser")
                    Task {
                        try? await actionsManager.performAction(target: alert.messages, action: .block, origin: reportOrigin)
                    }
                }
                Button(MailResourcesStrings.Localizable.buttonCancel, role: .cancel) {}
            } message: { alert in
                Text(alert.recipients.blockConfirmationMessage)
            }
            .confirmationDialog(
                MailResourcesStrings.Localizable.reportDisplayProblemTitle,
                isPresented: $reportedForDisplayProblemMessage.isPresent(),
                titleVisibility: .visible,
                presenting: reportedForDisplayProblemMessage
            ) { message in
                Button(MailResourcesStrings.Localizable.buttonAccept) {
                    Task { await mailboxManager.reportDisplayProblem(message: message) }
                }
                Button(MailResourcesStrings.Localizable.buttonRefuse, role: .cancel) {}
            } message: { _ in
                Text(MailResourcesStrings.Localizable.reportDisplayProblemDescription)
            }
            .confirmationDialog(
                MailResourcesStrings.Localizable.reportPhishingTitle,
                isPresented: $reportedForPhishingMessages.isPresent(),
                titleVisibility: .visible,
                presenting: reportedForPhishingMessages
            ) { messages in
                Button(MailResourcesStrings.Localizable.buttonConfirm) {
                    Task { await mailboxManager.reportPhishing(messages: messages) }
                }
                Button(MailResourcesStrings.Localizable.buttonCancel, role: .cancel) {}
            } message: { messages in
                Text(MailResourcesStrings.Localizable.reportPhishingDescription(messages.count))
            }
            .confirmationDialog(
                Action.saveThreadInkDrive.title,
                isPresented: $messagesToDownload.isPresent(),
                titleVisibility: .visible,
                presenting: messagesToDownload
            ) { messages in
                Button(MailResourcesStrings.Localizable.buttonConfirm) {
                    Task { await mailboxManager.saveInKdrive(messages: messages) }
                }
                Button(MailResourcesStrings.Localizable.buttonCancel, role: .cancel) {}
            } message: { _ in
                Text(MailResourcesStrings.Localizable.downloadAlertDescription)
            }
            .confirmationDialog(
                MailResourcesStrings.Localizable.alertSenderNoReply,
                isPresented: $noReplyAlert.isPresent(),
                titleVisibility: .visible,
                presenting: noReplyAlert
            ) { alert in
                Button(MailResourcesStrings.Localizable.buttonContinue, action: alert.action)
                Button(MailResourcesStrings.Localizable.buttonClose, role: .cancel) {}
            }
            .snoozedFloatingPanel(
                messages: messagesToSnooze,
                initialDate: initialSnoozedDate,
                folder: frozenFolder?.freezeIfNeeded()
            )
            .euriaFloatingPanel(
                message: $messageToProcessWithEuria,
                noReplyAlert: $noReplyAlert,
                mailboxManager: mailboxManager
            )
            .mailLinkActivitySheet(item: $sharedMailLink)
    }

    @ToolbarContentBuilder
    private func toolbarItemGroups() -> some CustomizableToolbarContent {
        ToolbarItem(id: "thread.move", placement: .secondaryAction) {
            ControlGroup {
                ForEach(moveActions) { action in
                    Button { didTap(action: action) } label: {
                        Label(action.title, asset: action.icon)
                    }
                }
            } label: {
                Label(MailResourcesStrings.Localizable.buttonMore, systemImage: "arrow.forward.folder")
            }
        }
        .defaultCustomization(.visible, options: .alwaysAvailable)

        ToolbarItem(id: "thread.report", placement: .secondaryAction) {
            ControlGroup {
                ForEach(reportActions) { action in
                    Button { didTap(action: action) } label: {
                        Label(action.title, asset: action.icon)
                    }
                }
            } label: {
                Label(MailResourcesStrings.Localizable.buttonMore, systemImage: "nosign")
            }
        }
        .defaultCustomization(.visible, options: .alwaysAvailable)

        ToolbarItem(id: "thread.other", placement: .secondaryAction) {
            ControlGroup {
                ForEach(otherActions) { action in
                    if action == .shareMailLink {
                        shareMailLinkButton
                    } else {
                        Button { didTap(action: action) } label: {
                            Label(action.title, asset: action.icon)
                        }
                        .tint(getOtherActionTint(action: action))
                        .accessibilityLabel(getOtherItemAccessibilityLabel(action: action))
                    }
                }
            } label: {
                Label(MailResourcesStrings.Localizable.buttonMore, asset: MailResourcesAsset.plusActions.swiftUIImage)
            }
        }
        .defaultCustomization(.visible, options: .alwaysAvailable)
    }

    @ToolbarContentBuilder
    private func toolbarItemOther() -> some CustomizableToolbarContent {
        ToolbarItem(id: "thread.other.markAsRead", placement: .secondaryAction) {
            Button(action: didTapRead) {
                Label(
                    isRead ? MailResourcesStrings.Localizable.actionMarkAsUnread : MailResourcesStrings.Localizable
                        .actionMarkAsRead,
                    asset: isRead ? Action.markAsUnread.icon : Action.markAsRead.icon
                )
            }
        }
        .defaultCustomization(.hidden)

        ToolbarItem(id: "thread.other.shareMailLink", placement: .secondaryAction) {
            shareMailLinkButton
        }
        .defaultCustomization(.hidden)

        ToolbarItem(id: "thread.other.star", placement: .secondaryAction) {
            Button(action: didTapFlag) {
                Label(isFlagged ? MailResourcesStrings.Localizable.actionUnstar : MailResourcesStrings.Localizable
                    .actionStar,
                    asset: isFlagged ? MailResourcesAsset.starFull.swiftUIImage : MailResourcesAsset.star.swiftUIImage)
            }
            .tint(flaggedTint)
            .accessibilityLabel(isFlagged ? MailResourcesStrings.Localizable.actionUnstar : MailResourcesStrings
                .Localizable.actionStar)
        }
        .defaultCustomization(.hidden)

        if frozenMessages.count == 1 &&
            (mailboxManager.featureAvailableProvider.isAvailable(.summarize) ||
                mailboxManager.featureAvailableProvider.isAvailable(.translate)) {
            ToolbarItem(id: "thread.other.showEuriaActions", placement: .secondaryAction) {
                Button { didTap(action: .showEuriaActions) } label: {
                    Label(Action.showEuriaActions.title, asset: Action.showEuriaActions.icon)
                }
            }
            .defaultCustomization(.hidden)
        }

        ToolbarItem(id: "thread.other.saveThreadInkDrive", placement: .secondaryAction) {
            Button { didTap(action: .saveThreadInkDrive) } label: {
                Label(Action.saveThreadInkDrive.title, asset: Action.saveThreadInkDrive.icon)
            }
        }
        .defaultCustomization(.hidden)
    }

    @ToolbarContentBuilder
    private func toolbarItemReport() -> some CustomizableToolbarContent {
        ToolbarItem(id: "thread.report.blockList", placement: .secondaryAction) {
            Button { didTap(action: .blockList) } label: {
                Label(Action.blockList.title, asset: Action.blockList.icon)
            }
        }
        .defaultCustomization(.hidden)

        let spamAction: Action = frozenFolder?.role == .spam ? .nonSpam : .spam

        ToolbarItem(id: "thread.report.spam", placement: .secondaryAction) {
            Button { didTap(action: spamAction) } label: {
                Label(spamAction.title, asset: spamAction.icon)
            }
        }
        .defaultCustomization(.hidden)

        ToolbarItem(id: "thread.report.phishing", placement: .secondaryAction) {
            Button { didTap(action: .phishing) } label: {
                Label(Action.phishing.title, asset: Action.phishing.icon)
            }
        }
        .defaultCustomization(.hidden)
    }

    @ToolbarContentBuilder
    private func toolbarItemMove() -> some CustomizableToolbarContent {
        ToolbarItem(id: "thread.move.snooze", placement: .secondaryAction) {
            Button { didTap(action: .snooze) } label: {
                Label(Action.snooze.title, asset: Action.snooze.icon)
            }
        }
        .defaultCustomization(.hidden)

        ToolbarItem(id: "thread.move.archive", placement: .secondaryAction) {
            Button(action: didTapArchive) {
                Label(
                    isArchive ? MailResourcesStrings.Localizable.actionMoveToInbox : MailResourcesStrings.Localizable
                        .actionArchive,
                    asset: isArchive ? Action.moveToInbox.icon : Action.archive.icon
                )
            }
        }
        .defaultCustomization(.hidden)

        ToolbarItem(id: "thread.move.openMovePanel", placement: .secondaryAction) {
            Button { didTap(action: .openMovePanel) } label: {
                Label(Action.openMovePanel.title, asset: Action.openMovePanel.icon)
            }
        }
        .defaultCustomization(.hidden)

        ToolbarItem(id: "thread.move.delete", placement: .secondaryAction) {
            Button { didTap(action: .delete) } label: {
                Label(Action.delete.title, asset: Action.delete.icon)
            }
        }
        .defaultCustomization(.hidden)
    }

    @ToolbarContentBuilder
    private func toolbarItemReply() -> some CustomizableToolbarContent {
        ToolbarItem(id: "thread.reply.reply", placement: .topBarLeading) {
            Button { didTap(action: .reply) } label: {
                Label(Action.reply.title, asset: Action.reply.icon)
            }
            .disabled(!canPerformAction(Action.reply))
        }
        .defaultCustomization(.visible, options: .alwaysAvailable)

        ToolbarItem(id: "thread.reply.forward", placement: .topBarLeading) {
            Button { didTap(action: .forward) } label: {
                Label(Action.forward.title, asset: Action.forward.icon)
            }
            .disabled(!canPerformAction(Action.forward))
        }
        .defaultCustomization(.visible, options: .alwaysAvailable)

        if canReplyAll {
            ToolbarItem(id: "thread.reply.replyAll", placement: .topBarLeading) {
                Button { didTap(action: .replyAll) } label: {
                    Label(Action.replyAll.title, asset: Action.replyAll.icon)
                }
                .disabled(!canPerformAction(Action.replyAll))
            }
            .defaultCustomization(.visible, options: .alwaysAvailable)
        }
    }

    @ToolbarContentBuilder
    private func toolbarContainsOnlyScheduledDrafts() -> some CustomizableToolbarContent {
        ToolbarItem(id: "thread.move.delete.scheduled", placement: .topBarTrailing) {
            Button { didTap(action: .delete) } label: {
                Label(Action.delete.title, asset: Action.delete.icon)
            }
        }
        .defaultCustomization(.visible)
    }

    private var canReplyAll: Bool {
        guard let message = frozenMessages.lastMessageToExecuteAction(
            currentMailboxEmail: mailboxManager.mailbox.email,
            featureAvailableProvider: mailboxManager.featureAvailableProvider
        ) else { return false }
        return message.canReplyAll(
            currentMailboxEmail: mailboxManager.mailbox.email,
            aliases: mailboxManager.mailbox.aliases.toArray()
        )
    }

    private func didTapFlag() {
        Task {
            await tryOrDisplayError {
                try await actionsManager.performAction(
                    target: frozenMessages,
                    action: isFlagged ? .unstar : .star,
                    origin: otherOrigin
                )
            }
        }
    }

    private func didTapRead() {
        Task {
            await tryOrDisplayError {
                try await actionsManager.performAction(
                    target: frozenMessages,
                    action: isRead ? .markAsUnread : .markAsRead,
                    origin: otherOrigin
                )
            }
        }
    }

    private func didTapArchive() {
        Task {
            await tryOrDisplayError {
                try await actionsManager.performAction(
                    target: frozenMessages,
                    action: isArchive ? .moveToInbox : .archive,
                    origin: moveOrigin
                )
            }
        }
    }

    @ViewBuilder
    private var shareMailLinkButton: some View {
        if let message = frozenMessages.last, mailboxManager.mailbox.canShareMailLink {
            ShareMailLinkButton(sharedMailLink: $sharedMailLink, message: message, mailboxManager: mailboxManager) { _ in
                Label(Action.shareMailLink.title, asset: Action.shareMailLink.icon)
            }
        } else {
            Button { didTap(action: .shareMailLink) } label: {
                Label(Action.shareMailLink.title, asset: Action.shareMailLink.icon)
            }
        }
    }

    private func didTap(action: Action) {
        @InjectService var matomo: MatomoUtils
        matomo.track(eventWithCategory: .threadActions, name: action.matomoName)

        var origin: ActionOrigin

        switch action {
        case .reply, .replyAll, .forward:
            origin = replyOrigin
        case .blockList, .spam, .nonSpam, .phishing:
            origin = reportOrigin
        case .showEuriaActions, .saveThreadInkDrive, .markAsRead, .markAsUnread, .star, .unstar, .shareMailLink:
            origin = otherOrigin
        case .archive, .moveToInbox, .openMovePanel, .snooze, .delete:
            origin = moveOrigin
        default:
            return
        }

        Task {
            await tryOrDisplayError {
                try await actionsManager.performAction(
                    target: frozenMessages,
                    action: action,
                    origin: origin
                )
            }
        }
    }

    private func canPerformAction(_ action: Action) -> Bool {
        switch action {
        case .reply, .forward, .replyAll:
            return actionsManager.canSendEmails
        default:
            return true
        }
    }
}
