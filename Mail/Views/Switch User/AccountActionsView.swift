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

import InfomaniakCore
import InfomaniakCoreCommonUI
import InfomaniakCoreSwiftUI
import InfomaniakDI
import InfomaniakNotifications
import MailCore
import MailCoreUI
import SwiftModalPresentation
import SwiftUI

struct AccountActionsView: View {
    @Environment(\.currentUser) private var currentUser

    @State private var isShowingNewAccountView = false
    @State private var isShowingLogoutAlert = false

    private var actions: [Action] {
        return [.addAccount, .logoutAccount]
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(actions) { action in
                Button {
                    handleAction(action)
                } label: {
                    ActionButtonLabel(action: action)
                }
            }
        }
        .fullScreenCover(isPresented: $isShowingNewAccountView, onDismiss: {
            @InjectService var orientationManager: OrientationManageable
            orientationManager.setOrientationLock(.all)
        }, content: {
            SingleOnboardingView()
        })
        .logoutAlert(isPresented: $isShowingLogoutAlert, email: currentUser.value.email) {
            await logout(userId: currentUser.value.id)
        }
    }

    // MARK: - Actions

    private func handleAction(_ action: Action) {
        @InjectService var matomo: MatomoUtils
        matomo.track(eventWithCategory: .account, name: action.matomoName)

        switch action {
        case .addAccount:
            isShowingNewAccountView.toggle()
        case .logoutAccount:
            isShowingLogoutAlert = true
        default:
            return
        }
    }

    private func logout(userId: Int) async {
        @InjectService var matomo: MatomoUtils
        @InjectService var notificationService: InfomaniakNotifications
        @InjectService var accountManager: AccountManager

        matomo.track(eventWithCategory: .account, name: "logOutConfirm")

        await notificationService.removeStoredTokenFor(userId: userId)

        accountManager.removeTokenAndAccountFor(userId: userId)
        if let nextAccount = accountManager.accounts.first {
            accountManager.switchAccount(newUserId: nextAccount.userId)
        }

        async let _ = NotificationsHelper.updateUnreadCountBadge()
    }
}

#Preview {
    AccountActionsView()
}
