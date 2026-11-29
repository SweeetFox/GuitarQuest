import Foundation

/// Result of parsing a chord sheet. Turned into a `Song` by `SongImportService`.
struct ParsedChordSheet {
    var title: String
    var artist = ""
    var bpm: Double = 100
    var beatsPerBar = 4
    var key = ""
    var tuningID = Tuning.standard.id
    var leadInBeats: Double = 4
    var audioOffsetSeconds: Double = 0
    var chordEvents: [ChordEvent] = []
    var lyrics: [LyricLine] = []
    /// Chord names we couldn't parse (shown to the user after import).
    var unknownChords: [String] = []
}

/// Parses two common formats:
///
/// **ChordPro** (inline chords):
/// ```
/// {title: Creep}  {artist: Radiohead}  {tempo: 92}  {time: 4/4}  {tuning: standard}
/// {strum: D-DU-UDU}      ← 8 slots per bar: D down, U up, X mute, - rest (or folk/eighths/quarters/halves/whole)
/// {beats: 4}             ← default length of each chord (beats); default = one bar
/// {offset: 1.35}         ← seconds into your audio file where the first chord lands
/// [G]When you were here be[B]fore
/// [C:2]Couldn't look you [Cm:2]in the eye      ← ":2" = this chord lasts 2 beats
/// ```
/// **Chords over lyrics** (the usual format of Russian chord sites):
/// ```
/// Am            C
/// Белый снег, серый лёд
/// ```
/// `H` / `Hm` are read as B / Bm.
enum ChordSheetParser {
    static func parse(_ text: String, fallbackTitle: String) -> ParsedChordSheet {
        var parser = Parser(sheet: ParsedChordSheet(title: fallbackTitle))
        for rawLine in text.components(separatedBy: .newlines) {
            parser.consume(rawLine)
        }
        parser.flushPendingChords()
        return parser.sheet
    }

    // MARK: Strum patterns

    static func pattern(from value: String, beatsPerBar: Int) -> [Strum]? {
        switch value.lowercased().trimmingCharacters(in: .whitespaces) {
        case "folk", "campfire":        return StrumPatterns.folk
        case "eighths", "8ths", "downup": return StrumPatterns.eighthsDownUp
        case "downs", "punk":           return StrumPatterns.eighthDowns
        case "quarters", "4ths":        return StrumPatterns.quarterDowns
        case "halves":                  return StrumPatterns.halfDowns
        case "whole", "once":           return StrumPatterns.wholeDown
        default: break
        }
        let symbols = Array(value.uppercased().filter { "DUX-.".contains($0) })
        guard !symbols.isEmpty else { return nil }
        let step = Double(beatsPerBar) / Double(symbols.count)
        var strums: [Strum] = []
        for (index, symbol) in symbols.enumerated() {
            let offset = Double(index) * step
            switch symbol {
            case "D": strums.append(Strum(offset: offset, direction: .down))
            case "U": strums.append(Strum(offset: offset, direction: .up))
            case "X": strums.append(Strum(offset: offset, direction: .mute))
            default: continue
            }
        }
        return strums.isEmpty ? nil : strums
    }

    /// Repeats a one-bar pattern across a chord of any length.
    static func strums(_ pattern: [Strum], length: Double, beatsPerBar: Int) -> [Strum] {
        let bar = Double(beatsPerBar)
        var result: [Strum] = []
        var barStart = 0.0
        while barStart < length - 0.001 {
            for strum in pattern where strum.offset < bar && barStart + strum.offset < length - 0.001 {
                result.append(Strum(offset: barStart + strum.offset, direction: strum.direction))
            }
            barStart += bar
        }
        return result
    }

    // MARK: Parser state

    private struct Parser {
        var sheet: ParsedChordSheet
        var cursor: Double = 0
        var defaultBeats: Double?
        var pattern: [Strum] = StrumPatterns.folk
        var palmMuted = false
        /// Chords from a chord-only line, waiting for the lyric line below.
        var pendingChords: [String]?

        mutating func consume(_ rawLine: String) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                flushPendingChords()
                return
            }
            if line.hasPrefix("#") { return }
            if line.hasPrefix("{") && line.hasSuffix("}") {
                flushPendingChords()
                applyDirective(String(line.dropFirst().dropLast()))
                return
            }
            if let chords = chordLineTokens(line) {
                flushPendingChords()
                pendingChords = chords
                return
            }
            if let chords = pendingChords {
                pendingChords = nil
                appendLine(chords: chords, lyric: line)
                return
            }
            appendInlineLine(line)
        }

        mutating func flushPendingChords() {
            guard let chords = pendingChords else { return }
            pendingChords = nil
            appendLine(chords: chords, lyric: "")
        }

        // MARK: Lines

        private mutating func appendInlineLine(_ line: String) {
            var chords: [String] = []
            var lyric = ""
            var buffer = ""
            var inChord = false
            for character in line {
                if character == "[" && !inChord {
                    lyric += buffer
                    buffer = ""
                    inChord = true
                } else if character == "]" && inChord {
                    chords.append(buffer.trimmingCharacters(in: .whitespaces))
                    buffer = ""
                    inChord = false
                } else {
                    buffer.append(character)
                }
            }
            lyric += inChord ? "[" + buffer : buffer
            appendLine(chords: chords, lyric: lyric)
        }

        private mutating func appendLine(chords: [String], lyric: String) {
            let lineStart = cursor
            if chords.isEmpty {
                // A lyric line without chords: the previous chord rings on for one more bar.
                let bar = Double(sheet.beatsPerBar)
                if var last = sheet.chordEvents.popLast() {
                    last.durationBeats += bar
                    last.strums = ChordSheetParser.strums(pattern, length: last.durationBeats, beatsPerBar: sheet.beatsPerBar)
                    sheet.chordEvents.append(last)
                }
                cursor += bar
            } else {
                for token in chords {
                    let (name, explicitBeats) = Self.splitDuration(token)
                    let duration = explicitBeats ?? defaultBeats ?? Double(sheet.beatsPerBar)
                    if let shape = ChordLibrary.resolve(name) {
                        let strums = ChordSheetParser.strums(pattern, length: duration, beatsPerBar: sheet.beatsPerBar)
                        sheet.chordEvents.append(ChordEvent(beat: cursor, durationBeats: duration, chordID: shape.id,
                                                            strums: strums, palmMuted: palmMuted))
                    } else if !Self.isNoChord(name), !sheet.unknownChords.contains(name) {
                        sheet.unknownChords.append(name)
                    }
                    cursor += duration
                }
            }
            let text = lyric.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            if !text.isEmpty {
                sheet.lyrics.append(LyricLine(beat: lineStart, endBeat: max(cursor, lineStart + 1), text: text))
            }
        }

        /// A line made only of chord names (plus bar lines) → its chords; otherwise nil.
        private func chordLineTokens(_ line: String) -> [String]? {
            let words = line.split(whereSeparator: { $0.isWhitespace || $0 == "|" }).map(String.init)
            guard !words.isEmpty, !line.contains("[") else { return nil }
            var chords: [String] = []
            for word in words {
                if Self.isNoChord(word) { continue }
                let (name, _) = Self.splitDuration(word)
                guard ChordLibrary.resolve(name) != nil else { return nil }
                chords.append(word)
            }
            return chords.isEmpty ? nil : chords
        }

        // MARK: Directives

        private mutating func applyDirective(_ body: String) {
            let parts = body.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard let key = parts.first?.lowercased() else { return }
            let value = parts.count > 1 ? parts[1] : ""
            switch key {
            case "title", "t":
                if !value.isEmpty { sheet.title = value }
            case "artist", "subtitle", "st":
                sheet.artist = value
            case "tempo", "bpm":
                if let bpm = Double(value), (30...300).contains(bpm) { sheet.bpm = bpm }
            case "time":
                if let top = value.split(separator: "/").first, let beats = Int(top), (2...12).contains(beats) {
                    sheet.beatsPerBar = beats
                }
            case "key":
                sheet.key = value
            case "tuning":
                sheet.tuningID = Self.tuningID(for: value)
            case "strum", "pattern":
                if let parsed = ChordSheetParser.pattern(from: value, beatsPerBar: sheet.beatsPerBar) { pattern = parsed }
            case "beats":
                defaultBeats = Double(value).flatMap { $0 > 0 ? $0 : nil }
            case "offset":
                if let seconds = Double(value.replacingOccurrences(of: ",", with: ".")) { sheet.audioOffsetSeconds = seconds }
            case "lead_in", "leadin", "count_in":
                if let beats = Double(value), beats >= 0 { sheet.leadInBeats = beats }
            case "palm_mute", "pm":
                palmMuted = ["on", "yes", "true", "1"].contains(value.lowercased())
            default:
                break   // start_of_chorus, comment, capo… don't affect timing
            }
        }

        // MARK: Helpers

        static func splitDuration(_ token: String) -> (String, Double?) {
            guard let colon = token.lastIndex(of: ":") else { return (token, nil) }
            let name = String(token[..<colon])
            let beats = Double(token[token.index(after: colon)...])
            return (name, beats.flatMap { $0 > 0 ? $0 : nil })
        }

        static func isNoChord(_ name: String) -> Bool {
            ["N.C.", "NC", "N.C", "-", "%", "x", "X"].contains(name)
        }

        static func tuningID(for value: String) -> String {
            let v = value.lowercased().filter { !$0.isWhitespace && $0 != "-" && $0 != "_" }
            if v.contains("dropd") { return Tuning.dropD.id }
            if v.contains("half") || v.hasPrefix("eb") || v.hasPrefix("e♭") || v.contains("halfstep") { return Tuning.halfStepDown.id }
            return Tuning.standard.id
        }
    }
}

/// Timed lyrics in LRC format: `[mm:ss.xx] line`. Supports several timestamps per line and `[offset:±ms]`.
enum LRCParser {
    struct Line: Equatable {
        let time: TimeInterval
        let text: String
    }

    static func parse(_ text: String) -> [Line] {
        var lines: [Line] = []
        var offset: TimeInterval = 0
        for raw in text.components(separatedBy: .newlines) {
            var rest = Substring(raw.trimmingCharacters(in: .whitespaces))
            var times: [TimeInterval] = []
            while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<close]
                rest = rest[rest.index(after: close)...]
                if let time = timestamp(tag) {
                    times.append(time)
                } else if tag.lowercased().hasPrefix("offset:"),
                          let ms = Double(tag.dropFirst(7).trimmingCharacters(in: .whitespaces)) {
                    offset = ms / 1000
                }
            }
            let lyric = rest.trimmingCharacters(in: .whitespaces)
            for time in times { lines.append(Line(time: time, text: lyric)) }
        }
        // LRC convention: a positive offset makes lyrics appear earlier.
        return lines
            .map { Line(time: max(0, $0.time - offset), text: $0.text) }
            .sorted { $0.time < $1.time }
    }

    /// Converts timed lines to chart beats, using the song's tempo and audio offset.
    static func lyricLines(from lines: [Line], bpm: Double, audioOffset: TimeInterval) -> [LyricLine] {
        let secondsPerBeat = 60 / max(20, bpm)
        return lines.enumerated().map { index, line in
            let beat = (line.time - audioOffset) / secondsPerBeat
            let end = index + 1 < lines.count ? (lines[index + 1].time - audioOffset) / secondsPerBeat : beat + 8
            return LyricLine(beat: beat, endBeat: max(beat + 0.5, end), text: line.text.isEmpty ? "♪" : line.text)
        }
    }

    private static func timestamp(_ tag: Substring) -> TimeInterval? {
        let parts = tag.split(separator: ":")
        guard parts.count == 2,
              let minutes = Double(parts[0]),
              let seconds = Double(parts[1].replacingOccurrences(of: ",", with: ".")) else { return nil }
        return minutes * 60 + seconds
    }
}
