import SwiftUI
import SwiftData

/// Write or paste a song: chords over lyrics, or ChordPro with directives.
struct NewSongSheet: View {
    var onCreated: (Song, [String]) -> Void

    @Environment(LocalizationManager.self) private var loc
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var artist = ""
    @State private var bpm = 100
    @State private var text = ""
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(loc.t("new.songTitle"), text: $title)
                    TextField(loc.t("new.artist"), text: $artist)
                    Stepper(value: $bpm, in: 40...220) {
                        Text(verbatim: "\(loc.t("new.bpm")): \(bpm)")
                    }
                }
                Section {
                    TextEditor(text: $text)
                        .font(.system(.body, design: .monospaced))
                        .frame(minHeight: 260)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    Button(loc.t("new.pasteExample")) { text = Self.example }
                } header: {
                    Text(loc.t("new.text"))
                } footer: {
                    Text(loc.t("new.help"))
                }
                if let errorMessage {
                    Text(errorMessage).foregroundStyle(Tone.coral.face)
                }
            }
            .navigationTitle(loc.t("new.title"))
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
        }
    }

    private func save() {
        // Form fields become ChordPro directives. Directives already in the pasted text still apply after these.
        var header = "{tempo: \(bpm)}\n"
        let cleanTitle = title.trimmingCharacters(in: .whitespaces)
        let cleanArtist = artist.trimmingCharacters(in: .whitespaces)
        if !cleanTitle.isEmpty { header += "{title: \(cleanTitle)}\n" }
        if !cleanArtist.isEmpty { header += "{artist: \(cleanArtist)}\n" }
        do {
            let result = try SongImportService.importChordSheet(text: header + text,
                                                                fallbackTitle: cleanTitle.isEmpty ? loc.t("new.untitled") : cleanTitle,
                                                                context: context)
            Haptics.success()
            dismiss()
            onCreated(result.song, result.unknownChords)
        } catch {
            errorMessage = error.localizedDescription
            Haptics.error()
        }
    }

    /// Original demo text, not taken from any real song.
    private static let example = """
    {strum: D-DU-UDU}
    Am              C
    Strings are humming in the morning light
    G                     Em
    Counting to four and holding on tight
    [F]Every chord a [C]little step
    [G:2]Play it a[Am:2]gain
    """
}
