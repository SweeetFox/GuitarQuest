import SwiftUI
import SwiftData

/// Paste (or import) a chord sheet to replace a song's chart, e.g. chords-over-lyrics copied from a chord site.
struct ReplaceChartSheet: View {
    let song: Song

    @Environment(LocalizationManager.self) private var loc
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var showImporter = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $text)
                        .font(.system(.body, design: .monospaced))
                        .frame(minHeight: 300)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    Button(loc.t("replace.importFile")) { showImporter = true }
                } header: {
                    Text(song.title)
                } footer: {
                    Text(loc.t("replace.help"))
                }
                if let message {
                    Text(message).foregroundStyle(Tone.coral.face)
                }
            }
            .navigationTitle(loc.t("replace.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(loc.t("common.cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(loc.t("new.save")) { save() }
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: SongImportService.chordSheetTypes) { result in
                do {
                    text = try SongImportService.readText(at: result.get())
                } catch {
                    message = error.localizedDescription
                }
            }
        }
    }

    private func save() {
        do {
            let unknown = try SongImportService.replaceChart(of: song, with: text, context: context)
            Haptics.success()
            if unknown.isEmpty {
                dismiss()
            } else {
                message = loc.t("songbook.unknownChords \(unknown.joined(separator: ", "))")
                text = ""
            }
        } catch {
            message = error.localizedDescription
            Haptics.error()
        }
    }
}
