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
import InfomaniakCore
import InfomaniakCoreCommonUI
import InfomaniakCoreSwiftUI
import InfomaniakDI
import MailCore
import MailCoreUI
import MailResources
import SwiftModalPresentation
import SwiftUI

struct MailboxesManagementView: View {
    @EnvironmentObject private var mailboxManager: MailboxManager
    @EnvironmentObject private var navigationDrawerState: NavigationDrawerState

    @Environment(\.currentUser) private var currentUser

    @State private var mailboxes: [UIMailbox] = []

    private var currentMailbox: UIMailbox? {
        return mailboxes.first { $0.id == mailboxManager.mailboxObjectId }
    }

    private var otherMailboxes: [UIMailbox] {
        return mailboxes.filter { $0.id != mailboxManager.mailboxObjectId }
    }

    private var hasOtherMailboxes: Bool {
        return !otherMailboxes.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation {
                    navigationDrawerState.showMailboxes.toggle()
                    @InjectService var matomo: MatomoUtils
                    matomo.track(eventWithCategory: .menuDrawer, name: "mailboxes", value: navigationDrawerState.showMailboxes)
                }
            } label: {
                HStack(spacing: IKPadding.menuDrawerCellSpacing) {
                    MailResourcesAsset.envelope
                        .iconSize(.large)
                        .foregroundStyle(.tint)

                    if let currentMailbox {
                        Text(currentMailbox.emailIdn)
                            .textStyle(navigationDrawerState.showMailboxes ? .bodyMediumAccent : .bodyMedium)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if hasOtherMailboxes {
                        ChevronIcon(direction: navigationDrawerState.showMailboxes ? .up : .down)
                    }
                }
                .environment(\.isEnabled, true)
                .padding(IKPadding.menuDrawerCell)
            }
            .disabled(!hasOtherMailboxes)

            if navigationDrawerState.showMailboxes {
                VStack(alignment: .leading) {
                    ForEach(otherMailboxes) { mailbox in
                        MailboxCell(mailbox: mailbox)
                            .mailboxCellStyle(.menuDrawer)
                            .padding(IKPadding.menuDrawerCell)
                    }
                }
                .task {
                    try? await updateAccount()
                }
            }
        }
        .task(id: currentUser.value.id) {
            await observeMailboxes(for: currentUser.value.id)
        }
        .onChange(of: mailboxManager.mailboxObjectId) { _ in
            withAnimation {
                navigationDrawerState.showMailboxes = false
            }
        }
    }

    private func observeMailboxes(for userId: Int) async {
        @InjectService var mailboxInfosManager: MailboxInfosManager
        let mailboxesStream = mailboxInfosManager.mailboxesStream(for: userId) { mailboxes in
            mailboxes.webmailSorted().map(UIMailbox.init)
        }
        for await mailboxes in mailboxesStream {
            self.mailboxes = mailboxes
        }
    }

    private func updateAccount() async throws {
        @InjectService var accountManager: AccountManager
        guard let account = accountManager.account(for: currentUser.value.id) else { return }
        try await accountManager.updateUser(for: account)
    }
}

#Preview {
    MailboxesManagementView()
        .environmentObject(PreviewHelper.sampleMailboxManager)
        .accentColor(UserDefaults.shared.accentColor.primary.swiftUIColor)
        .environmentObject(NavigationDrawerState())
        .environment(\.currentUser, MandatoryEnvironmentContainer(value: PreviewHelper.sampleUser))
}
