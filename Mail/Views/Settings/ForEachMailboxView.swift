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

import InfomaniakDI
import MailCore
import MailCoreUI
import SwiftUI

struct ForEachMailboxView<Content: View>: View {
    let mailboxes: [UIMailbox]
    let content: (UIMailbox) -> Content

    init(mailboxes: [UIMailbox], @ViewBuilder content: @escaping (UIMailbox) -> Content) {
        self.mailboxes = mailboxes
        self.content = content
    }

    var body: some View {
        ForEach(mailboxes) { mailbox in
            content(mailbox)
        }
    }
}

private struct ObserveMailboxesModifier: ViewModifier {
    @Binding private var mailboxes: [UIMailbox]

    let userId: Int
    let excludedMailboxIds: [String]

    private var observationId: [String] {
        return [String(userId)] + excludedMailboxIds
    }

    init(mailboxes: Binding<[UIMailbox]>, userId: Int, excludedMailboxIds: [String]) {
        _mailboxes = mailboxes
        self.userId = userId
        self.excludedMailboxIds = excludedMailboxIds
    }

    func body(content: Content) -> some View {
        content
            .task(id: observationId) {
                await observeMailboxes()
            }
    }

    private func observeMailboxes() async {
        @InjectService var mailboxInfosManager: MailboxInfosManager
        let mailboxesStream = mailboxInfosManager.mailboxesStream(for: userId) { mailboxes in
            mailboxes
                .filter { !excludedMailboxIds.contains($0.objectId) }
                .webmailSorted()
                .map(UIMailbox.init)
        }
        for await mailboxes in mailboxesStream {
            self.mailboxes = mailboxes
        }
    }
}

extension View {
    func observeMailboxes(
        for userId: Int,
        excludedMailboxIds: [String] = [],
        into mailboxes: Binding<[UIMailbox]>
    ) -> some View {
        modifier(ObserveMailboxesModifier(mailboxes: mailboxes, userId: userId, excludedMailboxIds: excludedMailboxIds))
    }
}
