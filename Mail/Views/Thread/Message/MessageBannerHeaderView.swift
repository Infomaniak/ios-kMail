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

import DesignSystem
import IKSnackbar
import InfomaniakCoreCommonUI
import InfomaniakCoreSwiftUI
import InfomaniakDI
import MailCore
import MailCoreUI
import MailResources
import RealmSwift
import SwiftUI

struct MessageBannerHeaderView: View {
    @LazyInjectService var matomo: MatomoUtils

    @EnvironmentObject private var mailboxManager: MailboxManager
    @EnvironmentObject private var mainViewState: MainViewState

    @State private var isUnsubscribeSuccessful = false
    @State private var isAcknowledgeSuccessful = false

    let banners: [MessageBanner]

    @ObservedRealmObject var message: Message
    @ObservedRealmObject var mailbox: Mailbox

    var body: some View {
        ForEach(banners) { banner in
            let showBottomSeparator = banners.shouldShowBottomSeparator(for: banner)
            switch banner {
            case .displayContent:
                MessageHeaderActionView(
                    icon: MailResourcesAsset.emailActionWarning.swiftUIImage,
                    message: MailResourcesStrings.Localizable.alertBlockedImagesDescription,
                    showBottomSeparator: showBottomSeparator
                ) {
                    Button(MailResourcesStrings.Localizable.alertBlockedImagesDisplayContent) {
                        trackBannerEvent(for: banner)
                        withAnimation {
                            $message.localSafeDisplay.wrappedValue = true
                        }
                    }
                }
            case .encrypted:
                MessageEncryptionHeaderView(message: message, mailbox: mailbox)
            case .schedule(let scheduleDate, let draftResource):
                MessageScheduleHeaderView(
                    scheduleDate: scheduleDate,
                    draftResource: draftResource,
                    showBottomSeparator: showBottomSeparator
                )
            case .spam(let spamType):
                MessageHeaderAsyncActionView(
                    icon: spamType.icon,
                    message: spamType.message,
                    actionTitle: spamType.buttonTitle,
                    showBottomSeparator: showBottomSeparator
                ) {
                    trackBannerEvent(for: banner)
                    await spamAction(spamType: spamType)
                }
            case .unsubscribeLink:
                if !isUnsubscribeSuccessful {
                    MessageHeaderAsyncActionView(
                        icon: MailResourcesAsset.socialMediaFilled.swiftUIImage,
                        message: MailResourcesStrings.Localizable.messageComesFromDiscussionList,
                        actionTitle: MailResourcesStrings.Localizable.unsubscribeButtonTitle,
                        showBottomSeparator: showBottomSeparator,
                        asyncAction: unsubscribeAction
                    )
                }
            case .acknowledge:
                if !message.fromMe(currentMailboxEmail: mailbox.email) {
                    if !isAcknowledgeSuccessful && message.hasPendingAcknowledgement {
                        MessageHeaderAsyncActionView(
                            icon: MailResourcesAsset.envelope.swiftUIImage,
                            message: MailResourcesStrings.Localizable.acknowledgementMessage,
                            actionTitle: MailResourcesStrings.Localizable.sendConfirmationAction,
                            showBottomSeparator: showBottomSeparator,
                            asyncAction: acknowledgeAction
                        )
                    } else {
                        MessageHeaderActionView(
                            icon: MailResourcesAsset.check.swiftUIImage,
                            message: MailResourcesStrings.Localizable.acknowledgementMessageSent,
                            showBottomSeparator: showBottomSeparator
                        ) {}
                    }
                }
            case .reminder(let reminderDate, let canEdit):
                MessageReminderHeaderView(
                    reminderState: computeReminderState(from: reminderDate, canEdit: canEdit, message: message),
                    message: message,
                    showBottomSeparator: showBottomSeparator,
                    followUpAction: followUp
                )
            case .reminderWithSchedule(let reminderDelta):
                MessageReminderHeaderView(
                    reminderState: .scheduled(deltaMinutes: reminderDelta),
                    message: message,
                    showBottomSeparator: showBottomSeparator,
                    followUpAction: followUp
                )
            }
        }
    }

    private func spamAction(spamType: SpamHeaderType) async {
        switch spamType {
        case .moveInSpam:
            _ = try? await mailboxManager.move(messages: [message], to: .spam)
        case .enableSpamFilter:
            _ = try? await mailboxManager.activateSpamFilter()
        case .unblockRecipient(let sender):
            try? await mailboxManager.unblockSender(sender: sender)
        }
    }

    private func unsubscribeAction() async {
        @InjectService var snackbarPresenter: IKSnackBarPresentable
        trackBannerEvent(for: .unsubscribeLink)
        do {
            try await mailboxManager.apiFetcher.unsubscribe(messageResource: message.resource)
            snackbarPresenter.show(message: MailResourcesStrings.Localizable.snackbarUnsubscribeSuccess)
            withAnimation {
                isUnsubscribeSuccessful = true
            }
        } catch {
            snackbarPresenter.show(message: MailResourcesStrings.Localizable.snackbarUnsubscribeFailure)
        }
    }

    private func acknowledgeAction() async {
        @InjectService var snackbarPresenter: IKSnackBarPresentable
        trackBannerEvent(for: .acknowledge)
        do {
            try await mailboxManager.apiFetcher.acknowledgeMessage(messageResource: message.resource)
            try mailboxManager.transactionExecutor.writeTransaction { realm in
                if let live = realm.object(ofType: Message.self, forPrimaryKey: message.uid) {
                    live.acknowledgeStatus = .acknowledged
                }
            }
            snackbarPresenter.show(message: MailResourcesStrings.Localizable.snackbarAcknowledgementSuccess)
            withAnimation {
                isAcknowledgeSuccessful = true
            }
        } catch {
            snackbarPresenter.show(message: MailResourcesStrings.Localizable.snackbarAcknowledgementFailure)
        }
    }

    private func trackBannerEvent(for banner: MessageBanner) {
        matomo.track(eventWithCategory: .messageBanner, name: banner.matomoName)
    }

    private func followUp() {
        matomo.track(eventWithCategory: .messageBanner, name: "followUpReminder")
        Task { @MainActor in
            mainViewState.composeMessageIntent = .followUp(message: message, originMailboxManager: mailboxManager)
        }
    }

    private func computeReminderState(from reminderDate: Date, canEdit: Bool, message: Message) -> ReminderBannerState {
        var reminderState: ReminderBannerState
        if canEdit {
            if reminderDate > .now {
                reminderState = .futureEditable(date: reminderDate)
            } else {
                let recipients = message.to.toArray().map { $0.name.isEmpty ? $0.email : $0.name }
                reminderState = .pastEditable(date: reminderDate, recipients: recipients)
            }
        } else {
            let senders = message.from.toArray().map { $0.name.isEmpty ? $0.email : $0.name }
            reminderState = .displayOnly(date: reminderDate, senders: senders)
        }
        return reminderState
    }
}

#Preview {
    MessageBannerHeaderView(
        banners: [],
        message: PreviewHelper.sampleMessage,
        mailbox: PreviewHelper.sampleMailbox
    )
}
