import SwiftUI
import Theme
import UI

/// Asks what to import, then shows the import until it is done.
struct PackageImportSheet: View {
    @State private var model: PackageImportModel
    let onImported: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    init(url: URL, kind: PackageKind, onImported: @escaping () -> Void) {
        _model = State(initialValue: PackageImportModel(url: url, kind: kind))
        self.onImported = onImported
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AmgiSpacing.lg) {
                    fileHeader
                    phaseContent
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(AmgiSpacing.xl)
            }
            .background(palette.background)
            .safeAreaInset(edge: .bottom) { mainButton.padding(AmgiSpacing.lg) }
            .navigationTitle(model.kind == .deck ? L("Import Deck") : L("Restore Backup"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !model.isFinished {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L("Cancel")) {
                            if model.isRunning { model.cancel() } else { dismiss() }
                        }
                        .disabled(model.isCancelling)
                    }
                }
            }
        }
        .interactiveDismissDisabled(model.isRunning)
        .presentationDetents([.medium, .large])
    }

    private var fileHeader: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
            Text(model.url.lastPathComponent)
                .amgiFont(.cardTitle)
                .foregroundStyle(palette.textPrimary)
            if let size = model.fileSize {
                Text(size.formatted(.byteCount(style: .file)))
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
        }
    }

    @ViewBuilder
    private var phaseContent: some View {
        switch model.phase {
        case .ready:
            options
        case .asking(let cards):
            Text("This file has other study progress for \(cards) of the cards you already have. Use the newest progress of both? Keep yours if the deck comes from someone else.", bundle: .module)
                .amgiFont(.body)
        case .running(let detail):
            VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
                HStack(spacing: AmgiSpacing.sm) {
                    ProgressView()
                    Text(model.isCancelling ? L("Stopping…") : detail ?? L("Reading the file…"))
                        .amgiFont(.body)
                        .monospacedDigit()
                }
                .accessibilityElement(children: .combine)
                Text("Keep Ranvier open until this is done. A deck with many pictures can take several minutes.", bundle: .module)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
        case .finished(let summary):
            Label(summary, systemImage: "checkmark.circle")
                .amgiStatusText(.positive, font: .body)
        case .failed(let message):
            Text(message)
                .amgiStatusText(.danger, font: .body)
        }
    }

    @ViewBuilder
    private var options: some View {
        switch model.kind {
        case .deck:
            VStack(spacing: AmgiSpacing.md) {
                Toggle(L("Keep learning progress"), isOn: $model.keepsProgress)
                Toggle(L("Import deck options"), isOn: $model.keepsDeckOptions)
            }
            .amgiFont(.body)
        case .collection:
            Text("This replaces every deck and card in this profile. The cards you have now are saved in Settings > Backups first.", bundle: .module)
                .amgiFont(.body)
        }
        if let free = model.shortFreeSpace {
            Text("Only \(free.formatted(.byteCount(style: .file))) is free on this device. The import may not fit.", bundle: .module)
                .amgiStatusText(.warning, font: .caption)
        }
    }

    @ViewBuilder
    private var mainButton: some View {
        switch model.phase {
        case .ready, .failed:
            Button(role: model.kind == .collection ? .destructive : nil) {
                Task { await run() }
            } label: {
                Text(startTitle).frame(maxWidth: .infinity)
            }
            .buttonStyle(AmgiPrimaryButtonStyle())
            .controlSize(.large)
        case .asking:
            VStack(spacing: AmgiSpacing.sm) {
                Button { Task { await run(takesProgress: true) } } label: {
                    Text("Use the Newest", bundle: .module).frame(maxWidth: .infinity)
                }
                .buttonStyle(AmgiPrimaryButtonStyle())
                Button { Task { await run(takesProgress: false) } } label: {
                    Text("Keep Mine", bundle: .module).frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.large)
        case .running:
            EmptyView()
        case .finished:
            Button { dismiss() } label: {
                Text("Done", bundle: .module).frame(maxWidth: .infinity)
            }
            .buttonStyle(AmgiPrimaryButtonStyle())
            .controlSize(.large)
        }
    }

    private var startTitle: String {
        if case .failed = model.phase { return L("Try Again") }
        return model.kind == .deck ? L("Import") : L("Replace My Cards")
    }

    private func run(takesProgress: Bool? = nil) async {
        await model.run(takesProgress: takesProgress)
        if model.isFinished { onImported() }
    }
}
