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

import DesignSystem
import InfomaniakCoreSwiftUI
import InfomaniakDI
import MailCore
import MailCoreUI
import MailResources
import SwiftUI

struct UnavailableMailboxListView: View {
    @State private var lockedMailboxes: [UIMailbox] = []

    let currentUserId: Int

    var body: some View {
        VStack(alignment: .leading, spacing: IKPadding.huge) {
            if !lockedMailboxes.isEmpty {
                VStack(alignment: .leading, spacing: IKPadding.small) {
                    Text(MailResourcesStrings.Localizable.lockedMailboxTitle(lockedMailboxes.count))
                    ForEach(lockedMailboxes) { mailbox in
                        MailboxCell(mailbox: mailbox)
                            .mailboxCellStyle(.locked)
                            .allowsHitTesting(false)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, IKPadding.large)
        .task(id: currentUserId) {
            await observeLockedMailboxes(for: currentUserId)
        }
    }

    private func observeLockedMailboxes(for userId: Int) async {
        @InjectService var mailboxInfosManager: MailboxInfosManager
        let lockedMailboxesStream = mailboxInfosManager.mailboxesStream(for: userId) { mailboxes in
            mailboxes
                .filter(\.isLocked)
                .sorted { $0.mailboxId < $1.mailboxId }
                .map(UIMailbox.init)
        }
        for await lockedMailboxes in lockedMailboxesStream {
            self.lockedMailboxes = lockedMailboxes
        }
    }
}

#Preview {
    UnavailableMailboxListView(currentUserId: 0)
}
