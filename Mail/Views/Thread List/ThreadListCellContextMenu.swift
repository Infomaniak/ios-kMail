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
import MailResources
import SwiftModalPresentation
import SwiftUI

extension View {
    func actionsContextMenu(originFolder: Folder,
                            multipleSelectionViewModel: MultipleSelectionViewModel,
                            threadForUID: @escaping (String) -> Thread?) -> some View {
        modifier(ThreadListCellContextMenu(
            originFolder: originFolder,
            multipleSelectionViewModel: multipleSelectionViewModel,
            threadForUID: threadForUID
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
    let threadForUID: (String) -> Thread?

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
            .contextMenu(forSelectionType: String.self) { selectedUIDs in
                if let myThreadUID = selectedUIDs.first, let myThread = threadForUID(myThreadUID) {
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
            .mailCustomAlert(item: $blockSenderAlert) { blockSenderState in
                ConfirmationBlockRecipientView(
                    recipients: blockSenderState.recipients,
                    reportedMessages: blockSenderState.messages,
                    origin: listActionOrigin
                )
                .environment(\.currentUser, currentUser)
                .environmentObject(mailboxManager)
            }
            .mailCustomAlert(
                item: $reportedForDisplayProblemMessage
            ) { message in
                ReportDisplayProblemView(message: message)
            }
            .mailCustomAlert(
                item: $reportedForPhishingMessages
            ) { messages in
                ReportPhishingView(
                    messagesWithDuplicates: messages,
                    distinctMessageCount: messages.count
                )
            }
            .mailCustomAlert(item: $destructiveAlert) { item in
                DestructiveActionAlertView(destructiveAlert: item)
            }
            .mailCustomAlert(item: $messagesToDownload) { messages in
                ConfirmationSaveThreadInKdrive(targetMessages: messages)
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
