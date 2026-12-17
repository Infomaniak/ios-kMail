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
import RealmSwift
import SwiftModalPresentation
import SwiftUI
import VersionChecker

private extension View {
    func removeTopContentMargin() -> some View {
        if #available(iOS 17.0, *) {
            return contentMargins(.top, 0)
        } else {
            return self
        }
    }
}

struct ThreadListView: View {
    @InjectService private var platformDetector: PlatformDetectable

    @Environment(\.openURL) private var openURL

    @EnvironmentObject private var mainViewState: MainViewState

    @AppStorage(UserDefaults.shared.key(.threadDensity)) private var threadDensity = DefaultPreferences.threadDensity
    @AppStorage(UserDefaults.shared.key(.accentColor)) private var accentColor = DefaultPreferences.accentColor
    @AppStorage(UserDefaults.shared.key(.hasDismissedUpdateVersionView)) private var hasDismissedUpdateVersionView =
        DefaultPreferences.hasDismissedUpdateVersionView
    @AppStorage(UserDefaults.shared.key(.hasDismissedMacDisclaimerView)) private var hasDismissedMacDisclaimerView =
        DefaultPreferences.hasDismissedMacDisclaimerView

    @State private var fetchingTask: Task<Void, Never>?
    @State private var isRefreshing = false
    @ModalState private var isShowingUpdateAlert = false

    @StateObject private var viewModel: ThreadListViewModel
    @StateObject private var multipleSelectionViewModel: MultipleSelectionViewModel
    @StateObject private var scrollObserver = ScrollObserver()
    @ObservedObject private var networkMonitor = NetworkMonitor.shared

    private var shouldDisplayEmptyView: Bool {
        viewModel.isEmpty && viewModel.loadingPageTaskId == nil
    }

    private var shouldDisplayNoNetworkView: Bool {
        !networkMonitor.isConnected && viewModel.sections == nil
    }

    private var shouldDisplayFlushHeader: Bool {
        return !viewModel.isEmpty && (viewModel.frozenFolder.role == .trash || viewModel.frozenFolder.role == .spam)
    }

    private var shouldDisplayOSVersionWarning: Bool {
        return Constants.isUsingABreakableOSVersion && !hasDismissedUpdateVersionView && viewModel.frozenFolder.role == .inbox
    }

    private var isFABExtended: Bool {
        return scrollObserver.scrollDirection != .bottom
    }

    private var fabInactiveReason: String? {
        guard viewModel.mailboxManager.mailbox.permissions?.canSendEmails == false else { return nil }
        return MailResourcesStrings.Localizable.snackbarAdminDisabledMessageSending
    }

    private var selection: Binding<Thread?>? {
        return Binding(get: {
            mainViewState.selectedThread
        }, set: { newValue in
            guard !multipleSelectionViewModel.isEnabled else { return }
            mainViewState.selectedThread = newValue
        })
    }

    init(mailboxManager: MailboxManager,
         frozenFolder: Folder,
         selectedThreadOwner: SelectedThreadOwnable) {
        _viewModel = StateObject(wrappedValue: ThreadListViewModel(mailboxManager: mailboxManager,
                                                                   frozenFolder: frozenFolder,
                                                                   selectedThreadOwner: selectedThreadOwner))
        _multipleSelectionViewModel =
            StateObject(wrappedValue: MultipleSelectionViewModel())

        UITableViewCell.appearance().focusEffect = .none
        UICollectionViewCell.appearance().focusEffect = .none
    }

    var body: some View {
        VStack(spacing: 0) {
            ThreadListHeader(
                isMultipleSelectionEnabled: multipleSelectionViewModel.isEnabled,
                folder: viewModel.frozenFolder,
                unreadFilterOn: $viewModel.filterUnreadOn,
                isRefreshing: viewModel.isRefreshing
            )
            .id(viewModel.frozenFolder.id)

            QuotasAlertView(mailbox: viewModel.mailboxManager.mailbox)

            ScrollViewReader { proxy in
                List(selection: selection) {
                    if shouldDisplayFlushHeader {
                        FlushFolderView(
                            folder: viewModel.frozenFolder,
                            mailboxManager: viewModel.mailboxManager,
                            destructiveAlert: $mainViewState.destructiveAlert
                        )
                        .threadListCellAppearance()
                    }

                    if threadDensity == .compact {
                        ListVerticalInsetView(height: IKPadding.micro)
                    }

                    if shouldDisplayOSVersionWarning {
                        MailUpdateVersionView(isShowingUpdateAlert: $isShowingUpdateAlert)
                            .threadListCellAppearance()
                    }

                    if platformDetector.isMac && !hasDismissedMacDisclaimerView {
                        MacUsageDisclaimerView(hasDismissedMacDisclaimerView: $hasDismissedMacDisclaimerView)
                            .threadListCellAppearance()
                    }

                    ForEach(viewModel.sections ?? []) { section in
                        Section {
                            ForEach(section.threads) { thread in
                                // ZStack is needed for lazy ForEach on iOS 18
                                ZStack {
                                    ThreadListCell(viewModel: viewModel,
                                                   multipleSelectionViewModel: multipleSelectionViewModel,
                                                   thread: thread,
                                                   threadDensity: threadDensity,
                                                   accentColor: accentColor,
                                                   isSelected: mainViewState.selectedThread?.uid == thread.uid,
                                                   isMultiSelected: multipleSelectionViewModel.selectedItems[thread.uid] != nil)
                                        .draggableThread(multipleSelectionViewModel.selectedItems.isEmpty ?
                                            [thread.uid] : Array(multipleSelectionViewModel.selectedItems.keys),
                                            enabled: thread.isMovable) {
                                                multipleSelectionViewModel.disable()
                                        }
                                }
                                .threadListCellAppearance()
                                .tag(thread)
                            }
                        } header: {
                            if threadDensity != .compact {
                                Text(section.title)
                                    .textStyle(.bodySmallSecondary)
                            }
                        }
                    }

                    if !viewModel.filterUnreadOn {
                        LoadMoreButton(currentFolder: viewModel.frozenFolder)
                    }

                    ListVerticalInsetView(height: multipleSelectionViewModel.isEnabled ? 100 : IKPadding.medium)
                }
                .actionsContextMenu(
                    originFolder: viewModel.frozenFolder,
                    multipleSelectionViewModel: multipleSelectionViewModel
                )
                .listStyle(.plain)
                .removeTopContentMargin()
                .observeScroll(with: scrollObserver)
                .emptyState(isEmpty: shouldDisplayEmptyView) {
                    switch viewModel.frozenFolder.role {
                    case .inbox:
                        EmptyStateView.emptyInbox
                    case .trash:
                        EmptyStateView.emptyTrash
                    default:
                        EmptyStateView.emptyFolder
                    }
                }
                .emptyState(isEmpty: shouldDisplayNoNetworkView) {
                    EmptyStateView.noNetwork
                }
                .background(MailResourcesAsset.backgroundColor.swiftUIColor)
                .onAppear {
                    viewModel.scrollViewProxy = proxy
                }
                .appShadow()
            }
        }
        .id("\(accentColor.rawValue) \(threadDensity.rawValue)")
        .backButtonDisplayMode(.minimal)
        .refreshable {
            withAnimation {
                isRefreshing = true
            }
            if let fetchingTask {
                _ = await fetchingTask.result
            } else {
                await viewModel.fetchThreads()
            }
            withAnimation {
                isRefreshing = false
            }
        }
        .threadListTopBar(viewModel: viewModel, multipleSelectionViewModel: multipleSelectionViewModel)
        .threadListBottomBar(viewModel: viewModel, multipleSelectionViewModel: multipleSelectionViewModel)
        .ikFloatingActionButton(
            isPresented: !multipleSelectionViewModel.isEnabled,
            style: .ikFloatingActionButton(isExtended: isFABExtended, isInactive: fabInactiveReason != nil)
        ) {
            ExtendedFAB(
                title: MailResourcesStrings.Localizable.buttonNewMessage,
                icon: MailResourcesAsset.pencilPlain,
                isExtended: isFABExtended,
                inactiveReason: fabInactiveReason
            ) {
                @InjectService var matomo: MatomoUtils
                matomo.track(eventWithCategory: .newMessage, name: "openFromFab")
                mainViewState.composeMessageIntent = .new(originMailboxManager: viewModel.mailboxManager)
            }
        }
        .ignoresSafeArea(.keyboard)
        .shortcutModifier(viewModel: viewModel, multipleSelectionViewModel: multipleSelectionViewModel)
        .onAppear {
            networkMonitor.start()
            @InjectService var userActivityController: UserActivityController
            userActivityController.setCurrentActivity(mailbox: viewModel.mailboxManager.mailbox,
                                                      folder: mainViewState.selectedFolder)
        }
        .onChange(of: multipleSelectionViewModel.isEnabled) { isEnabled in
            scrollObserver.shouldObserve = !isEnabled
        }
        // swiftlint:disable:next trailing_closure
        .sceneLifecycle(willEnterForeground: {
            updateFetchingTask()
        })
        .task(id: viewModel.mailboxManager.mailbox.id) {
            updateFetchingTask()
        }
        .confirmationDialog(
            mainViewState.destructiveAlert?.title ?? "",
            isPresented: $mainViewState.destructiveAlert.isPresent(),
            titleVisibility: .visible,
            presenting: mainViewState.destructiveAlert
        ) { alert in
            Button(MailResourcesStrings.Localizable.buttonConfirm, role: .destructive) {
                Task { await alert.confirm() }
            }
            Button(MailResourcesStrings.Localizable.buttonCancel, role: .cancel) {}
        } message: { alert in
            Text(alert.message)
        }
        .confirmationDialog(
            MailResourcesStrings.Localizable.updateVersionTitle,
            isPresented: $isShowingUpdateAlert,
            titleVisibility: .visible
        ) {
            Button(MailResourcesStrings.Localizable.buttonUpdate) {
                @InjectService var matomo: MatomoUtils
                matomo.track(eventWithCategory: .updateVersion, name: "update")
                openURL(DeeplinkConstants.iosPreferences)
            }
            Button(MailResourcesStrings.Localizable.buttonLater) {
                @InjectService var matomo: MatomoUtils
                matomo.track(eventWithCategory: .updateVersion, name: "later")
            }
            Button(MailResourcesStrings.Localizable.buttonCancel, role: .cancel) {}
        } message: {
            Text(MailResourcesStrings.Localizable.updateVersionDescription)
        }
        .onChange(of: isShowingUpdateAlert) { isShowing in
            if !isShowing {
                hasDismissedUpdateVersionView = true
            }
        }
        .confirmationDialog(
            MailResourcesStrings.Localizable.editSendTitle,
            isPresented: $mainViewState.modifiedScheduleDraftResource.isPresent(),
            titleVisibility: .visible,
            presenting: mainViewState.modifiedScheduleDraftResource
        ) { container in
            Button(MailResourcesStrings.Localizable.buttonModify) {
                Task { await modifySchedule(draftResource: container.draftResource) }
            }
            Button(MailResourcesStrings.Localizable.buttonCancel, role: .cancel) {}
        } message: { _ in
            Text(MailResourcesStrings.Localizable.editSendDescription)
        }
        .matomoView(view: [MatomoUtils.View.threadListView.displayName, "Main"])
    }

    private func modifySchedule(draftResource: String) async {
        await tryOrDisplayError {
            let mailboxManager = viewModel.mailboxManager
            try await mailboxManager.moveScheduleToDraft(draftResource: draftResource)
            guard let draft = try await mailboxManager.loadRemotely(from: draftResource) else { return }
            DraftUtils.editDraft(
                from: draft,
                mailboxManager: mailboxManager,
                composeMessageIntent: $mainViewState.composeMessageIntent
            )
        }
    }

    private func updateFetchingTask() {
        guard fetchingTask == nil else { return }
        fetchingTask = Task {
            await viewModel.fetchThreads()
            fetchingTask = nil
        }
    }
}

#Preview {
    ThreadListView(
        mailboxManager: PreviewHelper.sampleMailboxManager,
        frozenFolder: PreviewHelper.sampleFolder,
        selectedThreadOwner: PreviewHelper.mockSelectedThreadOwner
    )
}
