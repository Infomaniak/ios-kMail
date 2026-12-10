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
import InfomaniakCoreCommonUI
@testable import MailCore
import Testing

@Suite
struct BulkMatomoNameTests {
    @Test("Bulk names preserve the action casing on the wire")
    func bulkNames() {
        #expect(Action.markAsRead.bulkMatomoName == "markAsRead")
        #expect(Action.markAsUnread.bulkMatomoName == "markAsUnread")
        #expect(Action.markAsRead.matomoName == "markAsSeen")
        #expect(Action.saveThreadInkDrive.bulkMatomoName == "saveThreadInkDrive")
        #expect(Action.archive.bulkMatomoName == "archive")
        #expect(MatomoUtils.bulkEventName(name: "markAsRead", numberOfItems: 1) == "bulkSingleMarkAsRead")
        #expect(MatomoUtils.bulkEventName(name: "markAsUnread", numberOfItems: 2) == "bulkMarkAsUnread")
        #expect(MatomoUtils.bulkEventName(name: "saveThreadInkDrive", numberOfItems: 2) == "bulkSaveThreadInkDrive")
        #expect(MatomoUtils.bulkEventName(name: "openBottomSheet", numberOfItems: 2) == "bulkOpenBottomSheet")
    }
}
