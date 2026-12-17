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

import Foundation
import MailResources
import RealmSwift

public struct DisplayExternalRecipientStatus {
    public enum ExternalRecipientType {
        case external
        case unknown
    }

    public enum State {
        case none
        case one(recipient: Recipient, type: ExternalRecipientType)
        case many(type: ExternalRecipientType)

        public var shouldDisplay: Bool {
            switch self {
            case .none:
                return false
            case .one, .many:
                return true
            }
        }

        public var recipientTitle: String {
            switch self {
            case .one(_, let type), .many(let type):
                return type == .external ? MailResourcesStrings.Localizable.externalDialogTitleRecipient : MailResourcesStrings
                    .Localizable.unknownDialogTitleRecipient
            default:
                return ""
            }
        }

        public var expeditorTitle: String {
            switch self {
            case .one(_, let type), .many(let type):
                return type == .external ? MailResourcesStrings.Localizable.externalDialogTitleExpeditor : MailResourcesStrings
                    .Localizable.unknownDialogTitleExpeditor
            default:
                return ""
            }
        }

        public var recipientDescription: String {
            switch self {
            case .none:
                return ""
            case .one(let recipient, _):
                return MailResourcesStrings.Localizable.externalDialogDescriptionRecipient(recipient.email)
            case .many:
                return MailResourcesStrings.Localizable.externalDialogDescriptionRecipientPlural
            }
        }

        public var expeditorDescription: String {
            switch self {
            case .none:
                return ""
            case .one(let recipient, _):
                return MailResourcesStrings.Localizable.externalDialogDescriptionExpeditor(recipient.email)
            case .many:
                return MailResourcesStrings.Localizable.externalDialogDescriptionExpeditorPlural
            }
        }

        public var tag: String {
            switch self {
            case .one(_, let type), .many(let type):
                return type == .external ? MailResourcesStrings.Localizable.externalTag : MailResourcesStrings.Localizable
                    .unknownTag
            default:
                return ""
            }
        }
    }

    let mailboxManager: MailboxManager
    let recipientsList: List<Recipient>

    public var state: State {
        var externalList = [Recipient]()
        let recipients = recipientsList
        for recipient in recipients {
            guard externalList.count < 2 else {
                break
            }

            guard recipient.isExternal(mailboxManager: mailboxManager) else {
                continue
            }

            externalList.append(recipient)
        }

        let type: ExternalRecipientType = (mailboxManager.mailbox.pack == .myKSuiteFree || mailboxManager.mailbox
            .pack == .myKSuitePlus) ? .unknown : .external

        if externalList.isEmpty {
            return .none
        } else if let recipient = externalList.first, externalList.count == 1 {
            return .one(recipient: recipient, type: type)
        } else {
            return .many(type: type)
        }
    }
}
