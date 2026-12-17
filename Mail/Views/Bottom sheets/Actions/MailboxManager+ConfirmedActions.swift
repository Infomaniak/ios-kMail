/*
 Infomaniak Mail - iOS App
 Copyright (C) 2026 Infomaniak Network SA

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

import IKSnackbar
import InfomaniakConcurrency
import InfomaniakCore
import InfomaniakCoreCommonUI
import InfomaniakCoreSwiftUI
import InfomaniakDI
import MailCore
import MailResources
import Sentry

extension MailboxManager {
    func saveInKdrive(messages: [Message]) async {
        await tryOrDisplayError {
            let filesURL = try await apiFetcher.download(messages: messages)
            try DeeplinkService().shareFilesToKdrive(filesURL)
        }
    }

    func reportDisplayProblem(message: Message) async {
        await tryOrDisplayError {
            let fileURL = try await apiFetcher.download(messages: [message])
            guard let firstFileURL = fileURL.first else { throw MailError.unknownError }

            let fileAttachment = Sentry.Attachment(path: firstFileURL.path,
                                                   filename: firstFileURL.lastPathComponent,
                                                   contentType: "message/rfc822")
            _ = SentrySDK.capture(message: "Message display problem reported") { scope in
                scope.addAttachment(fileAttachment)
            }

            showSnackbar(MailResourcesStrings.Localizable.snackbarDisplayProblemReported)
        }
    }

    func reportPhishing(messages: [Message]) async {
        await tryOrDisplayError {
            let latestResponses = try await messages.concurrentMap { message in
                try await self.apiFetcher.reportPhishing(message: message)
            }

            if latestResponses.allSatisfy({ $0 == true }) {
                let messagesFreeze = messages.map { $0.freezeIfNeeded() }
                _ = try await move(messages: messagesFreeze, to: .spam)
                showSnackbar(MailResourcesStrings.Localizable.snackbarReportPhishingConfirmation)
            } else {
                showSnackbar(MailResourcesStrings.Localizable.snackbarReportPhishingError)
            }
        }
    }

    private func showSnackbar(_ message: String) {
        @InjectService var snackbarPresenter: IKSnackBarPresentable
        snackbarPresenter.show(message: message)
    }
}
