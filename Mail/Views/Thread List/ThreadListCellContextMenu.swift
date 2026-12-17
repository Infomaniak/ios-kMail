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

import IKSnackbar
import InfomaniakCore
import InfomaniakCoreCommonUI
import InfomaniakDI
import MailCore
import MailCoreUI
import MailResources
import SwiftModalPresentation
import SwiftUI

extension View {
    func actionsContextMenu(originFolder: Folder,
                            multipleSelectionViewModel: MultipleSelectionViewModel) -> some View {
        modifier(ThreadListCellContextMenu(
            originFolder: originFolder,
            multipleSelectionViewModel: multipleSelectionViewModel
        ))
    }
}

struct ThreadListCellContextMenu: ViewModifier {
    @Environment(\.currentUser) private var currentUser
    @EnvironmentObject private var actionsManager: ActionsManager
    @EnvironmentObject private var mailboxManager: MailboxManager
    @EnvironmentObject private var actionsProvider: ActionsProvider

    @ModalState private var reportedForDisplayProblemMessage: Message?
    @ModalState private var reportedForPhishingMessages: [Message]?
    @ModalState private var blockSenderAlert: BlockRecipientAlertState?
    @ModalState private var blockSendersList: BlockRecipientState?
    @ModalState private var messagesToMove: [Message]?
    @ModalState private var destructiveAlert: DestructiveActionAlertState?
    @ModalState private var messagesToSnooze: [Message]?
    @ModalState private var messagesToDownload: [Message]?
    @ModalState private var sharedMailLink: IdentifiableURL?

    let originFolder: Folder?
    let multipleSelectionViewModel: MultipleSelectionViewModel

    private static let sendEmailActions: Set<Action> = [.reply, .replyAll, .forward]

    private var quickActionOrigin: ActionOrigin {
        .floatingPanelQuickAction(
            source: .threadList,
            originFolder: originFolder?.freezeIfNeeded(),
            nearestDestructiveAlert: $destructiveAlert,
            nearestMessagesToMoveSheet: $messagesToMove,
            nearestBlockSenderAlert: $blockSenderAlert,
            nearestBlockSendersList: $blockSendersList,
            nearestReportedForPhishingMessagesAlert: $reportedForPhishingMessages,
            nearestReportedForDisplayProblemMessageAlert: $reportedForDisplayProblemMessage,
            nearestMessagesToSnooze: $messagesToSnooze,
            messagesToDownload: $messagesToDownload
        )
    }

    private var listActionOrigin: ActionOrigin {
        .floatingPanelListAction(
            source: .threadList,
            originFolder: originFolder?.freezeIfNeeded(),
            nearestDestructiveAlert: $destructiveAlert,
            nearestMessagesToMoveSheet: $messagesToMove,
            nearestBlockSenderAlert: $blockSenderAlert,
            nearestBlockSendersList: $blockSendersList,
            nearestReportedForPhishingMessagesAlert: $reportedForPhishingMessages,
            nearestReportedForDisplayProblemMessageAlert: $reportedForDisplayProblemMessage,
            nearestMessagesToSnooze: $messagesToSnooze,
            messagesToDownload: $messagesToDownload
        )
    }

    private var initialSnoozedDate: Date? {
        guard let messagesToSnooze,
              let initialDate = messagesToSnooze.first?.snoozeEndDate,
              messagesToSnooze.allSatisfy({ $0.isSnoozed && $0.snoozeEndDate == initialDate })
        else { return nil }

        return initialDate
    }

    func body(content: Content) -> some View {
        content
            .contextMenu(forSelectionType: Thread.self) { selectedThreads in
                if let myThread = selectedThreads.first {
                    let quickActions = actionsProvider.actionsFor(
                        origin: quickActionOrigin,
                        messages: myThread.messages.toArray()
                    )
                    let listActions = actionsProvider.actionsFor(origin: listActionOrigin, messages: myThread.messages.toArray())

                    ControlGroup {
                        ForEach(quickActions) { action in
                            ContextMenuActionButtonView(
                                action: action,
                                role: isDestructiveAction(action, of: myThread),
                                thread: myThread,
                                disabled: Self.sendEmailActions.contains(action) && !actionsManager.canSendEmails,
                                onClick: performAction
                            )
                        }
                    }
                    .controlGroupStyle(.compactMenu)

                    ContextMenuActionButtonView(action: .activeMultiselect, role: nil, thread: myThread) { _, _ in
                        multipleSelectionViewModel.toggleMultipleSelection(of: myThread, withImpact: false)
                    }

                    ForEach(listActions) { action in
                        if action == .shareMailLink, mailboxManager.mailbox.canShareMailLink,
                           let message = myThread.messages.last {
                            ShareMailLinkButton(
                                sharedMailLink: $sharedMailLink,
                                message: message.freezeIfNeeded(),
                                mailboxManager: mailboxManager
                            ) { _ in
                                Label(Action.shareMailLink.title, asset: Action.shareMailLink.icon)
                            }
                        } else {
                            ContextMenuActionButtonView(
                                action: action,
                                role: isDestructiveAction(action, of: myThread),
                                thread: myThread,
                                disabled: Self.sendEmailActions.contains(action) && !actionsManager.canSendEmails,
                                onClick: performAction
                            )
                        }
                    }
                }
            }
            .sheet(item: $messagesToMove) { messages in
                MoveEmailView(
                    mailboxManager: mailboxManager,
                    movedMessages: messages,
                    originFolder: originFolder
                )
                .sheetViewStyle()
            }
            .mailFloatingPanel(item: $blockSendersList,
                               title: MailResourcesStrings.Localizable.blockAnExpeditorTitle) { blockSenderState in
                BlockSenderView(recipientsToMessage: blockSenderState.recipientsToMessage, origin: listActionOrigin)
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
                        try? await actionsManager.performAction(target: alert.messages, action: .block, origin: listActionOrigin)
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
            .snoozedFloatingPanel(
                messages: messagesToSnooze,
                initialDate: initialSnoozedDate,
                folder: originFolder?.freezeIfNeeded()
            )
            .mailLinkActivitySheet(item: $sharedMailLink)
    }

    private func performAction(for action: Action, thread: Thread) {
        if Self.sendEmailActions.contains(action), !actionsManager.canSendEmails {
            @InjectService var snackbarPresenter: IKSnackBarPresentable
            snackbarPresenter
                .show(message: MailResourcesStrings.Localizable.snackbarAdminDisabledEmailSendingFromAddress)
            return
        }

        Task {
            await tryOrDisplayError {
                try await actionsManager.performAction(
                    target: thread.messages.toArray(),
                    action: action,
                    origin: listActionOrigin
                )
            }
        }
    }

    private func isDestructiveAction(_ action: Action, of thread: Thread) -> ButtonRole? {
        guard action != .archive else {
            return nil
        }
        return action.isDestructive(for: thread) ? .destructive : nil
    }
}
