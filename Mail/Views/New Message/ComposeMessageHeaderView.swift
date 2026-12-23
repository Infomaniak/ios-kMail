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

import InfomaniakCoreCommonUI
import InfomaniakDI
import MailCore
import MailCoreUI
import MailResources
import RealmSwift
import SwiftUI

struct ComposeMessageHeaderView: View {
    @EnvironmentObject private var mailboxManager: MailboxManager

    @State private var showRecipientsFields = false

    @ObservedRealmObject var draft: Draft

    @FocusState var focusedField: ComposeViewFieldType?

    @Binding var autocompletionType: ComposeViewFieldType?
    @Binding var currentSignature: Signature?

    @Binding var isShowingSendOptionsPanel: Bool

    private var totalRecipients: Int {
        return draft.to.count + draft.cc.count + draft.bcc.count
    }

    private var isRecipientLimitExceeded: Bool {
        return totalRecipients > 99
    }

    var body: some View {
        VStack(spacing: 0) {
            ComposeMessageSenderMenu(
                currentSignature: $currentSignature,
                mailboxManager: mailboxManager,
                autocompletionType: autocompletionType,
                type: .from,
                draft: draft
            )

            ComposeMessageCellRecipients(
                recipients: $draft.to,
                showRecipientsFields: $showRecipientsFields,
                autocompletionType: $autocompletionType,
                focusedField: _focusedField,
                type: .to,
                areCCAndBCCEmpty: draft.cc.isEmpty && draft.bcc.isEmpty,
                isRecipientLimitExceeded: isRecipientLimitExceeded
            ) { recipients in
                try append(recipients, to: \.to, in: draft)
            }
            .accessibilityElement(children: .contain)

            if showRecipientsFields {
                ComposeMessageCellRecipients(
                    recipients: $draft.cc,
                    showRecipientsFields: $showRecipientsFields,
                    autocompletionType: $autocompletionType,
                    focusedField: _focusedField,
                    type: .cc,
                    isRecipientLimitExceeded: isRecipientLimitExceeded
                ) { recipients in
                    try append(recipients, to: \.cc, in: draft)
                }
                .accessibilityLabel(MailResourcesStrings.Localizable.ccTitle)

                ComposeMessageCellRecipients(
                    recipients: $draft.bcc,
                    showRecipientsFields: $showRecipientsFields,
                    autocompletionType: $autocompletionType,
                    focusedField: _focusedField,
                    type: .bcc,
                    isRecipientLimitExceeded: isRecipientLimitExceeded
                ) { recipients in
                    try append(recipients, to: \.bcc, in: draft)
                }
                .accessibilityLabel(MailResourcesStrings.Localizable.bccTitle)
            }

            ComposeMessageCellTextField(
                text: $draft.subject,
                focusedField: _focusedField,
                autocompletionType: autocompletionType,
                type: .subject
            )
            .accessibilityLabel(MailResourcesStrings.Localizable.subjectTitle)

            if let reminderOption = draft.reminderOption {
                ComposeMessageDateHeaderView(
                    isShowingSendOptionsPanel: $isShowingSendOptionsPanel,
                    icon: MailResourcesAsset.alarmClock.swiftUIImage,
                    message: reminderOption.headerText,
                    onCancel: cancelReminder
                )
            }

            if let scheduleOption = draft.scheduleOption {
                ComposeMessageDateHeaderView(
                    isShowingSendOptionsPanel: $isShowingSendOptionsPanel,
                    icon: MailResourcesAsset.clockPaperplane.swiftUIImage,
                    message: scheduleOption.headerText
                ) {
                    draft.setScheduleOption(nil, mailboxManager: mailboxManager)
                }
            }
        }
        .onAppear {
            showRecipientsFields = !draft.bcc.isEmpty || !draft.cc.isEmpty
        }
    }

    private func cancelReminder() {
        @InjectService var matomo: MatomoUtils
        matomo.track(eventWithCategory: .newMessage, name: "deactivateReminderBanner")
        draft.setReminderOption(nil, mailboxManager: mailboxManager)
    }

    private func append(
        _ recipients: [Recipient],
        to keyPath: ReferenceWritableKeyPath<Draft, RealmSwift.List<Recipient>>,
        in draft: Draft
    ) throws {
        guard !draft.isInvalidated,
              draft.isManagedByRealm,
              let liveDraft = draft.thaw(),
              let realm = liveDraft.realm else {
            throw MailError.draftNotFound
        }

        try realm.safeWrite {
            liveDraft[keyPath: keyPath].append(objectsIn: recipients)
        }
    }
}

#Preview {
    ComposeMessageHeaderView(
        draft: Draft(),
        autocompletionType: .constant(nil),
        currentSignature: .constant(nil),
        isShowingSendOptionsPanel: .constant(false)
    )
    .environmentObject(PreviewHelper.sampleMailboxManager)
}
