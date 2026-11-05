/*
 Infomaniak Mail - iOS App
 Copyright (C) 2022 Infomaniak Network SA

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
import InfomaniakCore
import InfomaniakCoreCommonUI
import InfomaniakCoreSwiftUI
import InfomaniakDI
import MailCore
import MailCoreUI
import MailResources
import RealmSwift
import SwiftUI

struct ThreadView: View {
    @EnvironmentObject private var mailboxManager: MailboxManager
    @EnvironmentObject private var actionsManager: ActionsManager

    @State private var displayNavigationTitle = false
    @State private var navigationTitleOpacity = 1.0
    @State private var externalTag: DisplayExternalRecipientStatus.State?

    @State private var scheduledAbsenceSummary: ScheduledAbsenceSummary?

    @ObservedRealmObject var thread: Thread

    private var isShowingSnoozedHeader: Bool {
        thread.isSnoozed && thread.snoozeEndDate != nil
    }

    var body: some View {
        ScrollView {
            VStack(spacing: IKPadding.mini) {
                VStack(alignment: .leading, spacing: IKPadding.mini) {
                    Text(thread.formattedSubject)
                        .threadTitle { titlePosition in
                            if #available(iOS 26.0, *) {
                                navigationTitleOpacity = 1 - titlePosition.offsetProgress
                            }
                            displayNavigationTitle = titlePosition.isFullyBellowNavigationBar
                        }
                        .opacity(navigationTitleOpacity)

                    if let externalTag {
                        ThreadTagsListView(externalTag: externalTag, searchFolderName: thread.searchFolderName)
                    }
                }
                .padding(.horizontal, value: .medium)

                if let scheduledAbsenceSummary {
                    ScheduledAbsenceHeaderView(
                        summary: scheduledAbsenceSummary,
                        showTopSeparator: true,
                        showBottomSeparator: !isShowingSnoozedHeader
                    )
                }

                if thread.isSnoozed, let snoozeEndDate = thread.snoozeEndDate {
                    SnoozedThreadHeaderView(date: snoozeEndDate, messages: thread.messages.toArray(), folder: thread.folder)
                }

                let isEmojiReactionAvailable = mailboxManager.featureAvailableProvider.isAvailable(.emojiReaction)
                MessageListView(
                    messages: thread.displayMessages(isEmojiReactionAvailable: isEmojiReactionAvailable).toArray(),
                    mailboxManager: mailboxManager
                )
                .environment(\.scheduledAbsenceDescriptions, scheduledAbsenceSummary?.descriptionsByEmail ?? [:])
            }
        }
        .task(id: "\(thread.uid)-\(thread.messages.count)") {
            await fetchScheduledAbsences()
        }
        .onChange(of: thread.uid) { _ in
            scheduledAbsenceSummary = nil
        }
        .background(MailResourcesAsset.backgroundColor.swiftUIColor)
        .coordinateSpace(name: "scrollView")
        .onAppear {
            @InjectService var matomo: MatomoUtils
            matomo.trackThreadInfo(of: thread)
        }
        .task {
            await markThreadAsReadIfNeeded(thread: thread)
        }
        .task {
            await computeExternalRecipientState()
        }
        .navigationTitle(displayNavigationTitle ? thread.formattedSubject : "")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarThreadViewStyle(appearance: displayNavigationTitle ? BarAppearanceConstants
            .threadViewNavigationBarScrolledAppearance : BarAppearanceConstants.threadViewNavigationBarAppearance)
        .backButtonDisplayMode(.minimal)
        .threadViewToolbar(frozenThread: thread.freezeIfNeeded())
        .id(thread.id)
        .matomoView(view: [MatomoUtils.View.threadView.displayName, "Main"])
    }

    private func fetchScheduledAbsences() async {
        guard mailboxManager.featureFlagsManager.isEnabled(.scheduledAbsence) else { return }

        let recipients = thread.scheduledAbsenceRecipients(
            isEmojiReactionAvailable: mailboxManager.featureAvailableProvider.isAvailable(.emojiReaction),
            currentMailboxEmail: mailboxManager.mailbox.email
        )
        let emails = recipients.map(\.email)
        let now = Date()
        guard let absences = try? await mailboxManager.apiFetcher.activeScheduledAbsences(emails: emails, startingAt: now),
              !Task.isCancelled else { return }

        scheduledAbsenceSummary = ScheduledAbsenceSummary(absencesByEmail: absences, orderedRecipients: recipients, now: now)
    }

    private func markThreadAsReadIfNeeded(thread: Thread) async {
        guard thread.hasUnseenMessages else { return }
        try? await actionsManager.performAction(
            target: thread.messages.toArray(),
            action: .markAsRead,
            origin: .toolbarLarge(group: .other, thread: thread)
        )
    }

    private func computeExternalRecipientState() async {
        let from = thread.from.freezeIfNeeded()
        externalTag = await Thread.displayExternalRecipientState(
            mailboxManager: mailboxManager,
            recipientsList: from
        )
    }
}

#Preview {
    ThreadView(thread: PreviewHelper.sampleThread)
        .environmentObject(PreviewHelper.sampleMailboxManager)
        .environment(\.currentUser, MandatoryEnvironmentContainer(value: PreviewHelper.sampleUser))
}
