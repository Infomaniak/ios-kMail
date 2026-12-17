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
import InfomaniakCoreCommonUI
import InfomaniakDI
import MailCore
import MailCoreUI
import MailResources
import SwiftModalPresentation
import SwiftUI

extension View {
    func actionsPanel(
        messages: Binding<[Message]?>,
        originFolder: Folder?,
        panelSource: ActionOrigin.FloatingPanelSource,
        isMultipleSelection: Bool = false,
        popoverArrowEdge: Edge,
        completionHandler: ((Action) -> Void)? = nil
    ) -> some View {
        return modifier(ActionsPanelViewModifier(
            messages: messages,
            originFolder: originFolder,
            panelSource: panelSource,
            isMultipleSelection: isMultipleSelection,
            popoverArrowEdge: popoverArrowEdge,
            completionHandler: completionHandler
        ))
    }
}

struct ActionsPanelViewModifier: ViewModifier {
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

    @Binding var messages: [Message]?
    let originFolder: Folder?
    let panelSource: ActionOrigin.FloatingPanelSource
    let isMultipleSelection: Bool
    var popoverArrowEdge: Edge
    var completionHandler: ((Action) -> Void)?

    private var listActionOrigin: ActionOrigin {
        .floatingPanelListAction(
            source: panelSource,
            originFolder: originFolder?.freezeIfNeeded(),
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

    private var quickActionOrigin: ActionOrigin {
        .floatingPanelQuickAction(
            source: panelSource,
            originFolder: originFolder?.freezeIfNeeded(),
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

    private var initialSnoozedDate: Date? {
        guard let messagesToSnooze,
              let initialDate = messagesToSnooze.first?.snoozeEndDate,
              messagesToSnooze.allSatisfy({ $0.isSnoozed && $0.snoozeEndDate == initialDate })
        else { return nil }

        return initialDate
    }

    private var panelStyle: AdaptivePanelStyle {
        guard let messages, messages.contains(where: { $0.isDraft }) else {
            return .native
        }
        return .selfSizing
    }

    func body(content: Content) -> some View {
        content.adaptivePanel(item: $messages, style: panelStyle,
                              popoverArrowEdge: popoverArrowEdge) { messages in
            ActionsView(
                target: messages,
                listActionOrigin: listActionOrigin,
                quickActionOrigin: quickActionOrigin,
                isMultipleSelection: isMultipleSelection,
                completionHandler: completionHandler
            )
            .environmentObject(actionsManager)
            .environmentObject(actionsProvider)
            .environmentObject(mailboxManager)
        }
        .sheet(item: $messagesToMove) { messages in
            MoveEmailView(
                mailboxManager: mailboxManager,
                movedMessages: messages,
                originFolder: originFolder,
                completion: completionHandler
            )
            .sheetViewStyle()
        }
        .mailFloatingPanel(item: $blockSendersList,
                           title: MailResourcesStrings.Localizable.blockAnExpeditorTitle) { blockSenderState in
            BlockSenderView(recipientsToMessage: blockSenderState.recipientsToMessage, origin: listActionOrigin)
        }
        .confirmationDialog(
            blockSenderAlert?.recipients
                .blockConfirmationTitle(currentUser: currentUser.value, mailboxManager: mailboxManager) ?? "",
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
                Task {
                    await mailboxManager.reportPhishing(messages: messages)
                    completionHandler?(.spam)
                }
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
            folder: originFolder?.freezeIfNeeded(),
            completionHandler: completionHandler
        )
        .euriaFloatingPanel(
            message: $messageToProcessWithEuria,
            noReplyAlert: $noReplyAlert,
            mailboxManager: mailboxManager,
            completionHandler: completionHandler
        )
    }
}
