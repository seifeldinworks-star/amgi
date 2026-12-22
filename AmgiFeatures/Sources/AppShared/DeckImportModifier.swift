//
//  DeckImportModifier.swift
//  AppShared
//
//  Created by Vladimir Gusev on 13.06.2026.
//

public import SwiftUI
import Theme
import UniformTypeIdentifiers

private struct DeckImportModifier: ViewModifier {
    @Binding var isPresented: Bool
    let onRefresh: () -> Void

    @State private var selection: URL?
    @State private var failure: String?

    func body(content: Content) -> some View {
        content
            .fileImporter(isPresented: $isPresented, allowedContentTypes: [.data]) { result in
                switch result {
                case .success(let url) where PackageKind(url) != nil:
                    selection = url
                case .success:
                    failure = L("Unsupported file type. Please select an .apkg or .colpkg file.")
                case .failure(let error):
                    failure = L("Could not select file: \(error.localizedDescription)")
                }
            }
            .packageImport($selection, onImported: onRefresh)
            .alert(
                L("Couldn't import deck"),
                isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } }),
                presenting: failure
            ) { _ in
                Button(L("OK"), role: .cancel) {}
            } message: { message in
                Text(message)
            }
    }
}

private struct PackageSelection: Identifiable {
    let url: URL
    let kind: PackageKind
    var id: URL { url }
}

extension View {
    /// Lets the user pick an Anki file and import it.
    public func deckImport(isPresented: Binding<Bool>, onRefresh: @escaping () -> Void = {}) -> some View {
        modifier(DeckImportModifier(isPresented: isPresented, onRefresh: onRefresh))
    }

    /// Shows the import sheet for `url` while it is set to an Anki package.
    package func packageImport(_ url: Binding<URL?>, onImported: @escaping () -> Void = {}) -> some View {
        sheet(item: Binding(
            get: { url.wrappedValue.flatMap { file in PackageKind(file).map { PackageSelection(url: file, kind: $0) } } },
            set: { url.wrappedValue = $0?.url }
        )) {
            PackageImportSheet(url: $0.url, kind: $0.kind, onImported: onImported)
        }
    }
}
