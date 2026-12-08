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

import SwiftUI
import UIKit

/// On Mac Catalyst (iPad idiom) the keyboard focus system is disabled, so the List never receives arrow keys.
/// This responder registers arrow key commands that take priority over the system scrolling behavior.
struct ThreadListKeyboardNavigationView: UIViewRepresentable {
    let selectedThreadUID: String?
    let onMove: (_ movingUp: Bool) -> Void

    func makeUIView(context: Context) -> KeyCommandResponderView {
        return KeyCommandResponderView()
    }

    func updateUIView(_ uiView: KeyCommandResponderView, context: Context) {
        uiView.onMove = onMove
        if uiView.selectedThreadUID != selectedThreadUID {
            uiView.selectedThreadUID = selectedThreadUID
            if selectedThreadUID != nil {
                DispatchQueue.main.async {
                    uiView.becomeFirstResponder()
                }
            }
        }
    }
}

final class KeyCommandResponderView: UIView {
    var onMove: ((_ movingUp: Bool) -> Void)?
    var selectedThreadUID: String?

    override var canBecomeFirstResponder: Bool {
        return true
    }

    override var keyCommands: [UIKeyCommand]? {
        return [
            makeKeyCommand(input: UIKeyCommand.inputUpArrow, action: #selector(moveUp)),
            makeKeyCommand(input: UIKeyCommand.inputDownArrow, action: #selector(moveDown))
        ]
    }

    private func makeKeyCommand(input: String, action: Selector) -> UIKeyCommand {
        let keyCommand = UIKeyCommand(input: input, modifierFlags: [], action: action)
        keyCommand.wantsPriorityOverSystemBehavior = true
        return keyCommand
    }

    @objc private func moveUp() {
        onMove?(true)
    }

    @objc private func moveDown() {
        onMove?(false)
    }
}
