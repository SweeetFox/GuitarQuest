import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct SongDetailView: View {
    @Bindable var song: Song

    @Environment(LocalizationManager.self) private var loc
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    private enum ImportTarget { case stem(StemKind), lyrics }

    @State private var tempo = 1.0
    @State private var startMuted = false
    @State private var playing = false
    @State private var importTarget: ImportTarget = .lyrics
    @State private var showImporter = false
    @State private var errorMessage: String?
    @State private var confirmDelete = false
    @State private var showReplaceChart = false

    private var importTypes: [UTType] {
        switch importTarget {
        case .stem: SongImportService.audioTypes
        case .lyrics: SongImportService.lyricTypes + SongImportService.chordSheetTypes
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                chords
                chartSection
                practiceSettings
                audioSection
                lyricsSection
                scoresSection
                if song.isCustom {
                    Button(loc.t("songbook.delete"), role: .destructive) { confirmDelete = true }
                        .buttonStyle(.tactile(.coral, kind: .outlined))
                }
            }
            .padding()
            .padding(.bottom, 90)
        }
        .background(Palette.background)
        .navigationTitle(song.title)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Button {
                playing = true
            } label: {
                Label(loc.t("song.play"), systemImage: "play.fill")
            }
            .buttonStyle(.tactile(.green))
            .padding(.horizontal)
            .padding(.vertical, 10)
            .background(.bar)
        }
        .fullScreenCover(isPresented: $playing) {
            ChordHighwayView(mode: .song(song), initialRate: tempo, startGuitarMuted: startMuted)
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: importTypes) { result in
            handleImport(result)
        }
        .alert(loc.t("song.importFailed"), isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button(loc.t("common.done"), role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .confirmationDialog(loc.t("songbook.delete"), isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(loc.t("songbook.delete"), role: .destructive) { delete() }
        }
        .sheet(isPresented: $showReplaceChart) {
            ReplaceChartSheet(song: song)
        }
    }

    private var chartSection: some View {
        VStack(spacing: 10) {
            Button(loc.t("replace.button")) { showReplaceChart = true }
                .buttonStyle(.tactile(.blue, kind: .outlined))
            if song.chartEditedByUser {
                Button(loc.t("replace.restore")) {
                    do { try SongImportService.restoreBuiltInChart(of: song, context: context) }
                    catch { errorMessage = error.localizedDescription }
                }
                .buttonStyle(.tactile(.orange, kind: .outlined))
            }
        }
    }

    // MARK: Sections

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(song.artist)
                .font(AppFont.headline)
                .foregroundStyle(Palette.inkSecondary)
            HStack(spacing: 10) {
                Badge(text: "\(Int(song.bpm)) BPM", tone: .blue)
                if !song.keySignature.isEmpty { Badge(text: song.keySignature, tone: .purple) }
                DifficultyDots(level: song.difficulty, tone: .orange)
            }
            Label(loc.t(key: song.tuning.nameKey), systemImage: "tuningfork")
                .font(AppFont.caption)
                .foregroundStyle(song.tuningID == Tuning.standard.id ? Palette.inkSecondary : Tone.orange.face)
            if !song.arrangementNote.isEmpty {
                Text(song.arrangementNote)
                    .font(AppFont.caption)
                    .foregroundStyle(Palette.inkSecondary)
            }
        }
        .tactileCard()
    }

    @ViewBuilder
    private var chords: some View {
        if !song.uniqueChordIDs.isEmpty {
            section(loc.t("song.chords")) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(song.uniqueChordIDs, id: \.self) { id in
                            if let shape = ChordLibrary.shape(for: id) {
                                ChordDiagramView(shape: shape)
                                    .frame(width: 84, height: 112)
                                    .tactileCard(padding: 8)
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        } else if !song.noteEvents.isEmpty {
            section(loc.t("intro.tab")) {
                TabPreview(notes: Array(song.noteEvents.sorted { $0.beat < $1.beat }.prefix(12)), tuning: song.tuning)
                    .frame(height: 130)
                    .tactileCard(padding: 10)
            }
        }
    }

    private var practiceSettings: some View {
        section(loc.t("song.practice")) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: "tortoise.fill").foregroundStyle(Palette.inkSecondary)
                    Slider(value: $tempo, in: 0.5...1, step: 0.05).tint(Tone.green.face)
                    Text(verbatim: "\(Int((tempo * 100).rounded()))%")
                        .font(AppFont.headline)
                        .foregroundStyle(Palette.ink)
                        .monospacedDigit()
                        .frame(width: 52)
                }
                Toggle(isOn: $startMuted) {
                    Text(loc.t("song.startMuted")).font(AppFont.body).foregroundStyle(Palette.ink)
                }
                .tint(Tone.green.face)
            }
            .tactileCard()
        }
    }

    private var audioSection: some View {
        section(loc.t("song.audio")) {
            VStack(spacing: 10) {
                ForEach(StemKind.allCases) { kind in
                    let file = stemFile(kind)
                    HStack(spacing: 12) {
                        Image(systemName: icon(for: kind))
                            .font(.system(size: 18, weight: .black))
                            .foregroundStyle(file == nil ? Palette.inkSecondary : Tone.blue.face)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(loc.t(key: kind.titleKey)).font(AppFont.headline).foregroundStyle(Palette.ink)
                            Text(file ?? loc.t("song.none"))
                                .font(AppFont.caption)
                                .foregroundStyle(Palette.inkSecondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer()
                        if file != nil {
                            Button { remove(kind) } label: { Image(systemName: "trash") }
                                .buttonStyle(TactileIconButtonStyle(tone: .neutral, size: 38))
                        }
                        Button(loc.t("song.import")) {
                            importTarget = .stem(kind)
                            showImporter = true
                        }
                        .buttonStyle(.tactile(.blue, fullWidth: false))
                    }
                    .tactileCard(padding: 12)
                }
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(loc.t("song.offset")).font(AppFont.headline).foregroundStyle(Palette.ink)
                        Spacer()
                        Stepper(value: $song.audioOffsetSeconds, in: -30...600, step: 0.05) {
                            Text(verbatim: String(format: "%.2f s", song.audioOffsetSeconds))
                                .font(AppFont.headline)
                                .monospacedDigit()
                                .foregroundStyle(Palette.ink)
                        }
                        .fixedSize()
                    }
                    Text(loc.t("song.offsetHint")).font(AppFont.caption).foregroundStyle(Palette.inkSecondary)
                }
                .tactileCard(padding: 12)
            }
        }
    }

    private var lyricsSection: some View {
        section(loc.t("song.lyrics")) {
            VStack(alignment: .leading, spacing: 10) {
                let lines = song.lyrics.sorted { $0.beat < $1.beat }
                if lines.isEmpty || lines.allSatisfy({ $0.text.hasPrefix("♪") }) {
                    Text(loc.t("song.noLyrics"))
                        .font(AppFont.body)
                        .foregroundStyle(Palette.inkSecondary)
                } else {
                    ForEach(Array(lines.prefix(6).enumerated()), id: \.offset) { _, line in
                        Text(line.text).font(AppFont.body).foregroundStyle(Palette.ink).lineLimit(1)
                    }
                    if lines.count > 6 {
                        Text(verbatim: "…").font(AppFont.body).foregroundStyle(Palette.inkSecondary)
                    }
                }
                Button(loc.t("song.importLyrics")) {
                    importTarget = .lyrics
                    showImporter = true
                }
                .buttonStyle(.tactile(.purple, kind: .outlined))
            }
            .tactileCard()
        }
    }

    @ViewBuilder
    private var scoresSection: some View {
        let scores = song.scores.sorted { $0.score > $1.score }.prefix(5)
        if !scores.isEmpty {
            section(loc.t("song.scores")) {
                VStack(spacing: 8) {
                    ForEach(Array(scores)) { score in
                        HStack {
                            StarsView(stars: score.stars, size: 14)
                            Text(score.accuracy, format: .percent.precision(.fractionLength(0)))
                                .font(AppFont.headline).foregroundStyle(Palette.ink)
                            if score.tempoRate < 0.99 {
                                Badge(text: "\(Int((score.tempoRate * 100).rounded()))%", tone: .orange)
                            }
                            Spacer()
                            Text(score.score, format: .number).font(AppFont.headline).foregroundStyle(Tone.gold.shadow)
                            Text(score.date, format: .dateTime.day().month())
                                .font(AppFont.caption).foregroundStyle(Palette.inkSecondary)
                        }
                        .tactileCard(padding: 10)
                    }
                }
            }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(AppFont.title).foregroundStyle(Palette.ink)
            content()
        }
    }

    // MARK: Actions

    private func stemFile(_ kind: StemKind) -> String? {
        switch kind {
        case .backing: song.backingTrackFile
        case .vocals:  song.vocalStemFile
        case .guitar:  song.guitarStemFile
        }
    }

    private func icon(for kind: StemKind) -> String {
        switch kind {
        case .backing: "music.quarternote.3"
        case .vocals:  "music.mic"
        case .guitar:  "guitars.fill"
        }
    }

    private func handleImport(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            switch importTarget {
            case .stem(let kind): try SongImportService.importAudio(from: url, as: kind, into: song, context: context)
            case .lyrics: try SongImportService.importLyrics(from: url, into: song, context: context)
            }
            Haptics.success()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func remove(_ kind: StemKind) {
        do { try SongImportService.removeAudio(kind, from: song, context: context) } catch { errorMessage = error.localizedDescription }
    }

    private func delete() {
        for kind in StemKind.allCases where stemFile(kind) != nil { remove(kind) }
        context.delete(song)
        try? context.save()
        dismiss()
    }
}
