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

import Foundation
@testable import MailCore
import Testing

@Suite
struct BulkMatomoNameTests {
    @Test("Bulk read events are split between read and unread while other actions keep their name")
    func bulkNames() {
        #expect(Action.markAsRead.bulkMatomoName == "markAsRead")
        #expect(Action.markAsUnread.bulkMatomoName == "markAsUnread")
        #expect(Action.markAsRead.matomoName == "markAsSeen")
        #expect(Action.saveThreadInkDrive.bulkMatomoName == "saveThreadInkDrive")
        #expect(Action.archive.bulkMatomoName == "archive")
    }
}
