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

@testable import Infomaniak_Mail
@testable import MailCore
import RealmSwift
import Testing

@MainActor
@Suite
struct ThreadListKeyboardNavigationTests {
    private let threads = ["a", "b", "c"].map { Self.makeThread(uid: $0) }

    @Test("Down arrow selects the next thread")
    func movesDown() {
        let thread = ThreadListViewModel.adjacentThread(in: threads, selectedThreadUID: "a", movingUp: false)
        #expect(thread?.uid == "b")
    }

    @Test("Up arrow selects the previous thread")
    func movesUp() {
        let thread = ThreadListViewModel.adjacentThread(in: threads, selectedThreadUID: "b", movingUp: true)
        #expect(thread?.uid == "a")
    }

    @Test("Selection stays at the list boundaries", arguments: [("a", true), ("c", false)])
    func stopsAtBoundaries(selectedThreadUID: String, movingUp: Bool) {
        let thread = ThreadListViewModel.adjacentThread(in: threads, selectedThreadUID: selectedThreadUID, movingUp: movingUp)
        #expect(thread == nil)
    }

    @Test("Without a selection, down selects the first thread and up the last one", arguments: [(false, "a"), (true, "c")])
    func startsFromBoundary(movingUp: Bool, expectedUID: String) {
        let thread = ThreadListViewModel.adjacentThread(in: threads, selectedThreadUID: nil, movingUp: movingUp)
        #expect(thread?.uid == expectedUID)
    }

    @Test("Threads presented as drafts are skipped")
    func skipsDrafts() {
        let threads = [Self.makeThread(uid: "a"), Self.makeThread(uid: "draft", isDraft: true), Self.makeThread(uid: "c")]

        let thread = ThreadListViewModel.adjacentThread(in: threads, selectedThreadUID: "a", movingUp: false)

        #expect(thread?.uid == "c")
    }

    private static func makeThread(uid: String, isDraft: Bool = false) -> Thread {
        let message = Message()
        message.uid = "message-\(uid)"
        message.isDraft = isDraft

        let thread = Thread()
        thread.uid = uid
        thread.messages.append(message)
        return thread
    }
}
