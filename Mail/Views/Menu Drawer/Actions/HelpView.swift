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
import SwiftModalPresentation
import SwiftUI

struct HelpView: View {
    private struct HelpAction: Identifiable, Equatable {
        var id: String {
            return destination.absoluteString
        }

        let title: String
        let destination: URL
        let shouldOpenUpdateVersionAlert: Bool

        static let faq = HelpAction(
            title: MailResourcesStrings.Localizable.helpFAQ,
            destination: URL(string: MailResourcesStrings.Localizable.faqUrl)!,
            shouldOpenUpdateVersionAlert: false
        )
        static let chatbot = HelpAction(
            title: MailResourcesStrings.Localizable.helpChatbot,
            destination: URLConstants.chatbot.url,
            shouldOpenUpdateVersionAlert: true
        )
    }

    @LazyInjectService private var matomo: MatomoUtils

    @Environment(\.openURL) private var openURL

    @ModalState(wrappedValue: nil, context: ContextKeys.help) private var updateVersionAlert: HelpAction?

    private let actions: [HelpAction] = [.faq, .chatbot]

    var body: some View {
        List {
            Section {
                ForEach(actions) { action in
                    VStack(alignment: .leading, spacing: 0) {
                        Button {
                            if action.shouldOpenUpdateVersionAlert && Constants.isUsingABreakableOSVersion {
                                updateVersionAlert = action
                            } else {
                                openURL(action.destination)
                            }
                        } label: {
                            Text(action.title)
                                .textStyle(.body)
                        }
                        .padding(.vertical, 16)
                        .padding(.horizontal, 24)

                        if action != actions.last {
                            IKDivider()
                                .padding(.horizontal, 8)
                        }
                    }
                }
                .listRowBackground(MailResourcesAsset.backgroundColor.swiftUIColor)
                .listRowSeparator(.hidden)
                .listRowInsets(.init())
            } header: {
                Text(MailResourcesStrings.Localizable.helpSubtitle)
                    .textStyle(.bodySmallSecondary)
            }
            .listSectionSeparator(.hidden)
        }
        .listStyle(.plain)
        .background(MailResourcesAsset.backgroundColor.swiftUIColor)
        .navigationTitle(MailResourcesStrings.Localizable.buttonHelp)
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            MailResourcesStrings.Localizable.updateVersionTitle,
            isPresented: $updateVersionAlert.isPresent(),
            titleVisibility: .visible,
            presenting: updateVersionAlert
        ) { action in
            Button(MailResourcesStrings.Localizable.buttonUpdate) {
                matomo.track(eventWithCategory: .updateVersion, name: "update")
                openURL(DeeplinkConstants.iosPreferences)
            }
            Button(MailResourcesStrings.Localizable.buttonLater) {
                matomo.track(eventWithCategory: .updateVersion, name: "later")
                openURL(action.destination)
            }
            Button(MailResourcesStrings.Localizable.buttonCancel, role: .cancel) {}
        } message: { _ in
            Text(MailResourcesStrings.Localizable.updateVersionDescription)
        }
    }
}

#Preview {
    HelpView()
}
