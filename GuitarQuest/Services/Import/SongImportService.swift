import AVFoundation
import SwiftData
import UniformTypeIdentifiers

enum StemKind: String, CaseIterable, Identifiable, Sendable {
    /// Full mix or instrumental.
    case backing
    case vocals
    /// Separate guitar stem. Lets "mute guitar" work with real audio.
    case guitar

    var id: String { rawValue }
    var titleKey: String { "import.stem.\(rawValue)" }
}

/// Imports the user's own files into the Songbook. Everything is copied into the app's Documents folder, so the
/// originals can be moved or deleted afterwards. Phase 4 calls these from `.fileImporter`.
@MainActor
enum SongImportService {
    enum ImportError: LocalizedError {
        case unreadableText
        case unsupportedAudio
        case noChordsFound

        var errorDescription: String? {
            switch self {
            case .unreadableText:   "The file couldn't be read as text (UTF-8 or Windows-1251)."
            case .unsupportedAudio: "This audio file couldn't be decoded. Try MP3, M4A, WAV or AIFF."
            case .noChordsFound:    "No chords were recognised in this file."
            }
        }
    }

    static let audioTypes: [UTType] = [.mp3, .mpeg4Audio, .wav, .aiff, .audio]
    static let chordSheetTypes: [UTType] = [.plainText, .text]
        + ["cho", "chopro", "chordpro", "crd"].compactMap { UTType(filenameExtension: $0) }
    static let lyricTypes: [UTType] = [.plainText] + ["lrc"].compactMap { UTType(filenameExtension: $0) }

    // MARK: Audio

    /// Copies an audio file into the app and attaches it to `song` as a stem (replacing any previous one).
    static func importAudio(from source: URL, as kind: StemKind, into song: Song, context: ModelContext) throws {
        let accessing = source.startAccessingSecurityScopedResource()
        defer { if accessing { source.stopAccessingSecurityScopedResource() } }

        let directory = AudioFileLocator.importDirectory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let ext = source.pathExtension.isEmpty ? "m4a" : source.pathExtension.lowercased()
        let fileName = "\(song.id)-\(kind.rawValue)-\(UUID().uuidString.prefix(8)).\(ext)"
        let destination = directory.appending(path: fileName)
        try FileManager.default.copyItem(at: source, to: destination)

        do {
            _ = try AVAudioFile(forReading: destination)   // validate that it decodes before attaching
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw ImportError.unsupportedAudio
        }

        let previous = stemFile(kind, of: song)
        setStemFile(kind, of: song, to: fileName)
        deleteImportedFile(named: previous)
        try context.save()
    }

    static func removeAudio(_ kind: StemKind, from song: Song, context: ModelContext) throws {
        deleteImportedFile(named: stemFile(kind, of: song))
        setStemFile(kind, of: song, to: nil)
        try context.save()
    }

    // MARK: Chord sheets

    /// Creates a new Songbook song from a ChordPro or chords-over-lyrics text file.
    @discardableResult
    static func importChordSheet(from url: URL, context: ModelContext) throws -> (song: Song, unknownChords: [String]) {
        let text = try readText(at: url)
        return try importChordSheet(text: text, fallbackTitle: url.deletingPathExtension().lastPathComponent, context: context)
    }

    /// Same, from pasted text.
    @discardableResult
    static func importChordSheet(text: String, fallbackTitle: String, context: ModelContext) throws -> (song: Song, unknownChords: [String]) {
        let sheet = ChordSheetParser.parse(text, fallbackTitle: fallbackTitle)
        guard !sheet.chordEvents.isEmpty else { throw ImportError.noChordsFound }

        let uniqueChords = Set(sheet.chordEvents.map(\.chordID))
        let hasBarre = uniqueChords.contains { ChordLibrary.shape(for: $0)?.isBarre == true }
        let song = Song(id: "custom-\(UUID().uuidString.lowercased())",
                        title: sheet.title,
                        artist: sheet.artist.isEmpty ? "—" : sheet.artist,
                        bpm: sheet.bpm,
                        beatsPerBar: sheet.beatsPerBar,
                        keySignature: sheet.key,
                        tuningID: sheet.tuningID,
                        difficulty: min(5, max(1, uniqueChords.count / 2 + (hasBarre ? 2 : 0))),
                        isCustom: true,
                        arrangementNote: "Imported chord sheet",
                        leadInBeats: sheet.leadInBeats,
                        chordEvents: sheet.chordEvents,
                        lyrics: sheet.lyrics,
                        audioOffsetSeconds: sheet.audioOffsetSeconds)
        context.insert(song)
        try context.save()
        return (song, sheet.unknownChords)
    }

    /// Replaces a song's chart (chords, and lyrics if the sheet has any) with a pasted or imported chord sheet.
    /// Stems, offset and scores are kept. Tempo, time signature, tuning and offset change only if the sheet sets
    /// them with directives. Returns chord names that couldn't be parsed.
    @discardableResult
    static func replaceChart(of song: Song, with text: String, context: ModelContext) throws -> [String] {
        let sheet = ChordSheetParser.parse(text, fallbackTitle: song.title)
        guard !sheet.chordEvents.isEmpty else { throw ImportError.noChordsFound }
        let lowered = text.lowercased()
        song.chordEvents = sheet.chordEvents
        song.noteEvents = []
        if !sheet.lyrics.isEmpty { song.lyrics = sheet.lyrics }
        if lowered.contains("{tempo") || lowered.contains("{bpm") { song.bpm = sheet.bpm }
        if lowered.contains("{time") { song.beatsPerBar = sheet.beatsPerBar }
        if lowered.contains("{tuning") { song.tuningID = sheet.tuningID }
        if lowered.contains("{offset") { song.audioOffsetSeconds = sheet.audioOffsetSeconds }
        if lowered.contains("{key") { song.keySignature = sheet.key }
        song.arrangementNote = "Your chart (replaced from a chord sheet)."
        song.chartEditedByUser = !song.isCustom
        try context.save()
        return sheet.unknownChords
    }

    /// Undo `replaceChart` for a built-in song: restores the catalog chart and markers.
    static func restoreBuiltInChart(of song: Song, context: ModelContext) throws {
        guard let original = SongCatalog.makeSongs().first(where: { $0.id == song.id }) else { return }
        song.chartEditedByUser = false
        song.lyrics = original.lyrics
        song.refreshChart(from: original)
        try context.save()
    }

    /// Replaces a song's lyrics with chord-sheet lyrics or timed LRC lyrics.
    static func importLyrics(from url: URL, into song: Song, context: ModelContext) throws {
        let text = try readText(at: url)
        let timed = LRCParser.parse(text)
        if !timed.isEmpty {
            song.lyrics = LRCParser.lyricLines(from: timed, bpm: song.bpm, audioOffset: song.audioOffsetSeconds)
        } else {
            let sheet = ChordSheetParser.parse(text, fallbackTitle: song.title)
            song.lyrics = sheet.lyrics
        }
        try context.save()
    }

    // MARK: Helpers

    static func readText(at url: URL) throws -> String {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        // Many Russian chord files are still Windows-1251.
        if let text = String(data: data, encoding: .utf8) { return text }
        if let text = String(data: data, encoding: .windowsCP1251) { return text }
        throw ImportError.unreadableText
    }

    private static func stemFile(_ kind: StemKind, of song: Song) -> String? {
        switch kind {
        case .backing: song.backingTrackFile
        case .vocals:  song.vocalStemFile
        case .guitar:  song.guitarStemFile
        }
    }

    private static func setStemFile(_ kind: StemKind, of song: Song, to name: String?) {
        switch kind {
        case .backing: song.backingTrackFile = name
        case .vocals:  song.vocalStemFile = name
        case .guitar:  song.guitarStemFile = name
        }
    }

    /// Deletes only files we imported; bundled resources are never touched.
    private static func deleteImportedFile(named name: String?) {
        guard let name, !name.isEmpty else { return }
        let url = AudioFileLocator.importDirectory.appending(path: name)
        try? FileManager.default.removeItem(at: url)
    }
}
