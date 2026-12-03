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

import MailCore
import MailCoreUI
import SwiftUI

struct ShareMailLinkButton<Label: View>: View {
    private struct InvalidLinkError: Error {}

    @State private var isGeneratingLink = false

    @Binding var sharedMailLink: IdentifiableURL?

    let message: Message
    let mailboxManager: MailboxManager
    @ViewBuilder let label: (_ isGeneratingLink: Bool) -> Label

    var body: some View {
        Button(action: generateLink) {
            label(isGeneratingLink)
        }
        .accessibilityIdentifier(Action.shareMailLink.accessibilityIdentifier)
    }

    private func generateLink() {
        guard !isGeneratingLink else { return }
        isGeneratingLink = true

        Task {
            await tryOrDisplayError {
                let result = try await mailboxManager.apiFetcher.shareMailLink(message: message)
                guard let url = URL(string: result.url) else { throw InvalidLinkError() }
                sharedMailLink = IdentifiableURL(url: url)
            }
            isGeneratingLink = false
        }
    }
}

extension View {
    func mailLinkActivitySheet(item: Binding<IdentifiableURL?>, onDismiss: (() -> Void)? = nil) -> some View {
        sheet(item: item, onDismiss: onDismiss) { sharedMailLink in
            ActivityView(activityItems: [sharedMailLink.url])
                .presentationDetents([.medium, .large])
        }
    }
}
