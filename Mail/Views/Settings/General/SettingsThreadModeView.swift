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

import InfomaniakCoreCommonUI
import InfomaniakCoreSwiftUI
import InfomaniakDI
import MailCore
import MailCoreUI
import MailResources
import SwiftModalPresentation
import SwiftUI

struct ThreadModeSettingUpdate: Identifiable {
    let id = UUID()
    let newSetting: ThreadMode
}

struct SettingsThreadModeView: View {
    @LazyInjectService private var accountManager: AccountManager

    @State private var selectedValue: ThreadMode
    @ModalState(wrappedValue: nil, context: ContextKeys.settings) private var threadModeSettingUpdate: ThreadModeSettingUpdate?

    init() {
        _selectedValue = State(wrappedValue: UserDefaults.shared.threadMode)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            List {
                SettingsSectionTitleView(title: MailResourcesStrings.Localizable.settingsSelectDisplayModeDescription)
                    .settingsCell()

                ForEach(ThreadMode.allCases, id: \.rawValue) { value in
                    SettingsOptionCell(
                        value: value,
                        isSelected: value == selectedValue,
                        isLast: value == ThreadMode.allCases.last
                    ) {
                        if value != selectedValue {
                            @InjectService var matomo: MatomoUtils
                            matomo.track(eventWithCategory: .settingsThreadMode, name: value.rawValue)
                            threadModeSettingUpdate = ThreadModeSettingUpdate(newSetting: value)
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
        .background(MailResourcesAsset.backgroundColor.swiftUIColor)
        .navigationTitle(MailResourcesStrings.Localizable.settingsThreadModeTitle)
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            MailResourcesStrings.Localizable.settingsThreadModeWarningTitle(threadModeSettingUpdate?.newSetting.title ?? ""),
            isPresented: $threadModeSettingUpdate.isPresent(),
            titleVisibility: .visible,
            presenting: threadModeSettingUpdate
        ) { threadModeUpdate in
            Button(MailResourcesStrings.Localizable.buttonConfirm) {
                Task { await updateThreadMode(threadModeUpdate.newSetting) }
            }
            Button(MailResourcesStrings.Localizable.buttonCancel, role: .cancel) {}
        } message: { _ in
            Text(MailResourcesStrings.Localizable.settingsThreadModeWarningDescription)
        }
    }

    private func updateThreadMode(_ newSetting: ThreadMode) async {
        selectedValue = newSetting
        await accountManager.cleanAllRealms()
        UserDefaults.shared.threadMode = newSetting
    }
}

#Preview {
    SettingsThreadModeView()
}
