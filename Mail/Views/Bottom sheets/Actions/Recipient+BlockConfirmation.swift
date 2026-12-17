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

import InfomaniakCore
import InfomaniakCoreCommonUI
import MailCore
import MailResources

extension [Recipient] {
    func blockConfirmationTitle(currentUser: UserProfile, mailboxManager: MailboxManager) -> String {
        guard count == 1, let recipient = first else {
            return MailResourcesStrings.Localizable.blockMultipleExpeditorsTitle(count)
        }

        let contact = CommonContactCache.getOrCreateContact(contactConfiguration: .correspondent(
            correspondent: recipient,
            contextUser: currentUser,
            contextMailboxManager: mailboxManager
        ))
        return MailResourcesStrings.Localizable.blockExpeditorTitle(contact.fullName)
    }

    var blockConfirmationMessage: String {
        guard count == 1, let recipient = first else {
            return MailResourcesStrings.Localizable.confirmationToBlockMultipleExpeditorsText
        }
        return MailResourcesStrings.Localizable.confirmationToBlockAnExpeditorText(recipient.email)
    }
}
