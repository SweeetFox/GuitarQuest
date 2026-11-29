import SwiftUI
import SwiftData

struct SongbookView: View {
    enum Filter: String, CaseIterable, Identifiable {
        case all, builtIn, custom, withAudio
        var id: String { rawValue }
    }

    @Environment(LocalizationManager.self) private var loc
    @Environment(\.modelContext) private var context
    @Query(sort: \Song.title) private var songs: [Song]

    @State private var query = ""
    @State private var filter: Filter = .all
    @State private var artist: String?
    @State private var path: [String] = []
    @State private var showImporter = false
    @State private var showNewSong = false
    @State private var message: String?

    private var artists: [String] {
        Array(Set(songs.map(\.artist))).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private var filtered: [Song] {
        songs.filter { song in
            switch filter {
            case .all: break
            case .builtIn: if song.isCustom { return false }
            case .custom: if !song.isCustom { return false }
            case .withAudio: if song.backingTrackFile == nil && song.vocalStemFile == nil && song.guitarStemFile == nil { return false }
            }
            if let artist, song.artist != artist { return false }
            guard !query.isEmpty else { return true }
            return song.title.localizedCaseInsensitiveContains(query) || song.artist.localizedCaseInsensitiveContains(query)
        }
    }

    private var grouped: [(artist: String, songs: [Song])] {
        Dictionary(grouping: filtered, by: \.artist)
            .map { (artist: $0.key, songs: $0.value) }
            .sorted { $0.artist.localizedStandardCompare($1.artist) == .orderedAscending }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    filterBar
                    artistBar
                    if grouped.isEmpty {
                        MascotSpeechBubble(text: loc.t("songbook.empty"), mood: .thinking)
                            .padding(.top, 40)
                    }
                    LazyVStack(alignment: .leading, spacing: 18) {
                        ForEach(grouped, id: \.artist) { group in
                            VStack(alignment: .leading, spacing: 10) {
                                Text(group.artist)
                                    .font(AppFont.title)
                                    .foregroundStyle(Palette.ink)
                                ForEach(group.songs) { song in
                                    NavigationLink(value: song.id) {
                                        SongRow(song: song)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
                .padding()
            }
            .background(Palette.background)
            .navigationTitle(loc.t("songbook.title"))
            .searchable(text: $query, prompt: Text(loc.t("songbook.search")))
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button { showImporter = true } label: {
                            Label(loc.t("songbook.importSheet"), systemImage: "doc.text")
                        }
                        Button { showNewSong = true } label: {
                            Label(loc.t("songbook.newSong"), systemImage: "square.and.pencil")
                        }
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(Tone.green.face)
                    }
                }
            }
            .navigationDestination(for: String.self) { id in
                if let song = songs.first(where: { $0.id == id }) {
                    SongDetailView(song: song)
                }
            }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: SongImportService.chordSheetTypes) { result in
            importSheet(result)
        }
        .sheet(isPresented: $showNewSong) {
            NewSongSheet { song, unknown in
                path.append(song.id)
                if !unknown.isEmpty { message = loc.t("songbook.unknownChords \(unknown.joined(separator: ", "))") }
            }
        }
        .alert(loc.t("songbook.title"), isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button(loc.t("common.done"), role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
    }

    // MARK: Filters

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Filter.allCases) { item in
                    chip(loc.t(key: "songbook.filter.\(item.rawValue)"), selected: filter == item, tone: .blue) {
                        filter = item
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var artistBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(artists, id: \.self) { name in
                    chip(name, selected: artist == name, tone: .purple) {
                        artist = artist == name ? nil : name
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func chip(_ title: String, selected: Bool, tone: Tone, action: @escaping () -> Void) -> some View {
        Button {
            action()
            Haptics.select()
        } label: {
            Text(title)
                .font(AppFont.fixed(14, weight: .heavy))
                .lineLimit(1)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .foregroundStyle(selected ? tone.onFace : Palette.inkSecondary)
                .background(Capsule().fill(selected ? tone.face : Palette.surface))
                .overlay { Capsule().strokeBorder(selected ? tone.shadow : Palette.border, lineWidth: 2) }
        }
        .buttonStyle(.plain)
    }

    private func importSheet(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let imported = try SongImportService.importChordSheet(from: url, context: context)
            path.append(imported.song.id)
            if !imported.unknownChords.isEmpty {
                message = loc.t("songbook.unknownChords \(imported.unknownChords.joined(separator: ", "))")
            }
        } catch {
            message = error.localizedDescription
        }
    }
}

struct SongRow: View {
    @Environment(LocalizationManager.self) private var loc
    let song: Song

    private var tone: Tone {
        switch song.unitNumber {
        case 1: .green
        case 2: .blue
        case 3: .coral
        case 4: .purple
        default: song.isCustom ? .orange : .gold
        }
    }

    private var tuningBadge: String? {
        switch song.tuningID {
        case Tuning.dropD.id: "Drop D"
        case Tuning.halfStepDown.id: "E♭"
        case Tuning.wholeStepDown.id: "D std"
        default: nil
        }
    }

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: song.isRiff ? "music.note" : "guitars.fill")
                .font(.system(size: 22, weight: .black))
                .foregroundStyle(tone.onFace)
                .frame(width: 52, height: 52)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(tone.face))
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(tone.shadow).offset(y: 3))
            VStack(alignment: .leading, spacing: 4) {
                Text(song.title)
                    .font(AppFont.headline)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    DifficultyDots(level: song.difficulty, tone: tone)
                    if let tuningBadge {
                        Badge(text: tuningBadge, tone: .purple)
                    }
                    if let confidence = SongCatalog.confidence(of: song), confidence != .high {
                        Image(systemName: confidence == .placeholder ? "questionmark.circle.fill" : "ear")
                            .font(.system(size: 12, weight: .black))
                            .foregroundStyle(confidence == .placeholder ? Tone.coral.face : Tone.orange.face)
                    }
                    if song.backingTrackFile != nil || song.vocalStemFile != nil {
                        Image(systemName: "waveform").font(.system(size: 12, weight: .black)).foregroundStyle(Tone.blue.face)
                    }
                    if let unit = song.unitNumber {
                        Text(loc.t("unit.label \(unit)"))
                            .font(AppFont.fixed(11, weight: .heavy))
                            .foregroundStyle(Palette.inkSecondary)
                    }
                }
            }
            Spacer(minLength: 4)
            if let best = song.bestScore {
                StarsView(stars: best.stars, size: 13)
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .black))
                .foregroundStyle(Palette.inkSecondary)
        }
        .tactileCard(padding: 12)
    }
}

struct DifficultyDots: View {
    let level: Int
    let tone: Tone

    var body: some View {
        HStack(spacing: 3) {
            ForEach(1...5, id: \.self) { index in
                Circle()
                    .fill(index <= level ? tone.face : Tone.locked.face)
                    .frame(width: 7, height: 7)
            }
        }
    }
}

struct Badge: View {
    let text: String
    let tone: Tone

    var body: some View {
        Text(verbatim: text)
            .font(AppFont.fixed(11, weight: .heavy))
            .foregroundStyle(tone.onFace)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Capsule().fill(tone.face))
    }
}
