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

import AppIntents
import Foundation
import InfomaniakNotifications
import MailCore

public struct UIMailbox: Equatable, Hashable, Identifiable, Sendable {
    public let id: String
    public let emailIdn: String
    public let isLocked: Bool
    public let unseenMessages: Int
    public let hasRemoteUnseenMessages: Bool
    public let notificationTopicName: Topic

    public init(
        id: String,
        emailIdn: String,
        isLocked: Bool,
        unseenMessages: Int,
        hasRemoteUnseenMessages: Bool,
        notificationTopicName: Topic
    ) {
        self.id = id
        self.emailIdn = emailIdn
        self.isLocked = isLocked
        self.unseenMessages = unseenMessages
        self.hasRemoteUnseenMessages = hasRemoteUnseenMessages
        self.notificationTopicName = notificationTopicName
    }

    public func appEntityIdentifier() -> EntityIdentifier? {
        if #available(iOS 18.4, *) {
            return EntityIdentifier(for: MailAccountEntity.self, identifier: id)
        } else {
            return nil
        }
    }
}

public extension UIMailbox {
    init(mailbox: Mailbox) {
        self.init(
            id: mailbox.objectId,
            emailIdn: mailbox.emailIdn,
            isLocked: mailbox.isLocked,
            unseenMessages: mailbox.unseenMessages,
            hasRemoteUnseenMessages: mailbox.remoteUnseenMessages != 0,
            notificationTopicName: mailbox.notificationTopicName
        )
    }
}

public extension UIMailbox {
    static let preview = UIMailbox(
        id: "1_1",
        emailIdn: "test@example.com",
        isLocked: false,
        unseenMessages: 3,
        hasRemoteUnseenMessages: false,
        notificationTopicName: "mailbox-1"
    )
}
