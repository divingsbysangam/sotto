import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct HistoryTab: View {
    var appState: AppState
    @State private var historyManager = TranscriptionHistoryManager.shared
    @State private var searchText = ""
    @State var selectedID: UUID?
    @State private var detailEntry: TranscriptionEntry?
    @State private var confirmsClearAll = false
    @State private var isExporting = false
    @State private var showsExportError = false

    private var filteredEntries: [TranscriptionEntry] { historyManager.search(searchText) }
    private var selectedEntry: TranscriptionEntry? { historyManager.entries.first { $0.id == selectedID } }
    private func visibleWordCount(in entries: [TranscriptionEntry]) -> Int {
        entries.reduce(0) { $0 + historyManager.wordCount(for: $1.text) }
    }

    var body: some View {
        let entries = filteredEntries
        VStack(alignment: .leading, spacing: SottoDesign.spacing / 2) {
            SottoPageHeader(title: "Transcripts",
                            subtitle: "\(historyManager.entries.count) transcripts · stored on this Mac") {
                Menu(searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Export All" : "Export Results") {
                    Button("Plain Text…") { export(entries, as: .plainText) }
                    Button("Markdown…") { export(entries, as: .markdown) }
                    Button("JSON…") { export(entries, as: .json) }
                }
                .fixedSize()
                .disabled(isExporting || !entries.contains { TranscriptExportService.Record($0) != nil })
            }

            HStack(spacing: SottoDesign.spacing / 2) {
                HStack(spacing: SottoDesign.spacing / 2) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search transcripts", text: $searchText)
                        .textFieldStyle(.plain)
                        .accessibilityLabel("Search transcripts")
                    if !searchText.isEmpty {
                        SottoIconButton(symbol: .close, label: "Clear search") { searchText = "" }
                    }
                }
                .padding(.horizontal, SottoDesign.spacing / 2)
                .frame(height: 32)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                selectionActions
            }

            transcriptList(entries)

            HStack {
                Text("\(entries.count) transcript\(entries.count == 1 ? "" : "s") · \(visibleWordCount(in: entries)) words")
                    .foregroundStyle(.secondary)
                Spacer()
                if !historyManager.entries.isEmpty {
                    Button("Clear All") { confirmsClearAll = true }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                }
            }
            .font(.caption)
        }
        .padding(SottoDesign.spacing)
        .background(SottoDesign.charcoal)
        .sheet(item: $detailEntry) { entry in
            TranscriptDetailView(entryID: entry.id, historyManager: historyManager, appState: appState)
        }
        .alert("Export Failed", isPresented: $showsExportError) {
            Button("OK") {}
        } message: {
            Text("Choose a writable destination and try exporting again.")
        }
        .confirmationDialog("Delete all transcripts?", isPresented: $confirmsClearAll) {
            Button("Delete All Transcripts", role: .destructive) { historyManager.clearHistory() }
        } message: {
            Text("This removes every saved transcript from this Mac.")
        }
        .onChange(of: historyManager.entries) {
            if selectedEntry == nil { selectedID = nil }
        }
        .onChange(of: searchText) { selectedID = nil }
    }

    @MainActor private func export(_ entries: [TranscriptionEntry], as format: TranscriptExportService.Format) {
        let records = entries.compactMap(TranscriptExportService.Record.init)
        guard !records.isEmpty, !isExporting else { return }
        let panel = NSSavePanel()
        switch format {
        case .plainText: panel.allowedContentTypes = [.plainText]
        case .markdown: panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? UTType(importedAs: "net.daringfireball.markdown")]
        case .json: panel.allowedContentTypes = [.json]
        }
        panel.nameFieldStringValue = "Sotto Transcripts.\(format.rawValue)"
        panel.message = records.count == 1 ? "Save 1 transcript." : "Save \(records.count) transcripts."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        isExporting = true
        Task {
            defer { isExporting = false }
            do {
                try await Task.detached(priority: .userInitiated) {
                    try TranscriptExportService.write(records, as: format, to: url)
                }.value
            } catch {
                showsExportError = true
            }
        }
    }

    @ViewBuilder private func transcriptList(_ entries: [TranscriptionEntry]) -> some View {
        if entries.isEmpty {
            SottoEmptyState(symbol: .transcripts,
                            title: searchText.isEmpty ? "No transcripts yet" : "No matching transcripts",
                            detail: searchText.isEmpty ? "Use your shortcut, or drop an audio or video recording here." : "Try another word or clear your search.")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: SottoDesign.cornerRadius))
        } else {
            VStack(spacing: 0) {
                Text("RECENT")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, SottoDesign.spacing)
                    .padding(.top, SottoDesign.spacing / 2)
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(entries) { entry in
                            transcriptRow(entry)
                            if entry.id != entries.last?.id {
                                Divider().padding(.horizontal, SottoDesign.spacing)
                            }
                        }
                    }
                    .padding(.horizontal, SottoDesign.spacing / 2)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: SottoDesign.cornerRadius))
            .overlay(RoundedRectangle(cornerRadius: SottoDesign.cornerRadius).strokeBorder(Color.primary.opacity(0.1)))
        }
    }

    private func transcriptRow(_ entry: TranscriptionEntry) -> some View {
        Button { selectedID = entry.id } label: {
            HStack(spacing: SottoDesign.spacing / 2) {
                RoundedRectangle(cornerRadius: 6)
                    .fill(SottoDesign.cream.opacity(0.08))
                    .frame(width: 24, height: 24)
                    .overlay(Text(String((entry.sourceApp ?? "S").prefix(1))).font(.caption2.weight(.semibold)))
                    .accessibilityHidden(true)
                Text(entry.isFailed ? "Dictation failed: \(entry.failureReason ?? "Unknown error")" : entry.text.isEmpty ? "No transcript text" : entry.text)
                    .font(.caption)
                    .foregroundStyle(entry.isFailed ? SottoDesign.accent : SottoDesign.cream)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text([entry.sourceApp, entry.isFailed ? nil : "\(historyManager.wordCount(for: entry.text)) words"]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    .frame(minWidth: 100, alignment: .trailing)
                Text(entry.timestamp.formatted(.dateTime.hour().minute()))
                    .font(.caption2).foregroundStyle(.secondary)
                    .frame(minWidth: 54, alignment: .trailing)
            }
            .padding(.horizontal, SottoDesign.spacing / 2)
            .padding(.vertical, SottoDesign.spacing / 2)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .background(selectedID == entry.id ? SottoDesign.accent.opacity(0.16) : .clear,
                        in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .contextMenu {
            TranscriptActions(entry: entry, historyManager: historyManager, appState: appState) { detailEntry = entry }
        }
    }

    private var selectionActions: some View {
        HStack(spacing: SottoDesign.spacing / 2) {
            Button("Copy", systemImage: SottoSymbol.copy.rawValue) {
                if let entry = selectedEntry { appState.copyTranscript(entry.text) }
            }
            .disabled(selectedEntry == nil || selectedEntry?.isFailed == true)
            Button("Details", systemImage: SottoSymbol.details.rawValue) { detailEntry = selectedEntry }
                .disabled(selectedEntry == nil)
            Menu {
                if let entry = selectedEntry {
                    TranscriptActions(entry: entry, historyManager: historyManager, appState: appState) { detailEntry = entry }
                }
            } label: { Label("More", systemImage: SottoSymbol.more.rawValue) }
                .disabled(selectedEntry == nil)
        }
        .buttonStyle(.bordered)
        .tint(SottoDesign.cream.opacity(0.7))
    }
}
