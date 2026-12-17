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

import SwiftUI

@available(iOS, deprecated: 17.0, message: "Remove the UIKit attachment exporter fallback")
struct AttachmentsExporterModifier<Item: Identifiable>: ViewModifier {
    @Binding var item: Item?

    let urls: (Item) -> [URL]

    private var isPresented: Binding<Bool> {
        Binding {
            item != nil
        } set: { isPresented in
            if !isPresented {
                item = nil
            }
        }
    }

    func body(content: Content) -> some View {
        // The UIKit fallback can be removed once the minimum deployment target is iOS 17
        if #available(iOS 17.0, *) {
            content
                .fileExporter(
                    isPresented: isPresented,
                    items: item.map(urls)?.map(ExportableAttachment.init) ?? []
                ) { _ in
                    item = nil
                } onCancellation: {
                    item = nil
                }
        } else {
            content
                .sheet(item: $item) { item in
                    DocumentPicker(pickerType: .exportContent(urls(item)))
                        .ignoresSafeArea()
                }
        }
    }
}

public extension View {
    func attachmentsExporter<Item: Identifiable>(item: Binding<Item?>, urls: @escaping (Item) -> [URL]) -> some View {
        modifier(AttachmentsExporterModifier(item: item, urls: urls))
    }
}
