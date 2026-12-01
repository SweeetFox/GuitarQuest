import SwiftUI

/// "Before you start" sheet: teaches the shapes, pattern or riff, then START.
struct LessonIntroSheet: View {
    let lesson: Lesson
    /// The chart that will be played. nil for theory lessons.
    let practiceSong: Song?
    var onStart: () -> Void

    @Environment(LocalizationManager.self) private var loc

    private var tone: Tone {
        lesson.isCheckpoint ? .gold : (lesson.unit?.theme.tone ?? .green)
    }

    private var chordIDs: [String] {
        if !lesson.chordIDs.isEmpty { return lesson.chordIDs }
        return practiceSong?.uniqueChordIDs ?? []
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    MascotSpeechBubble(text: loc.t(key: "intro.tip.\(lesson.kind.rawValue)"), mood: .encouraging, mascotSize: 60)

                    let guide = TheoryContent.guide(for: lesson.id)
                    if !guide.isEmpty {
                        section(loc.t("intro.guide")) {
                            ForEach(Array(guide.enumerated()), id: \.offset) { index, page in
                                guideCard(page, number: index + 1)
                            }
                            Text(loc.t("intro.guideSkip"))
                                .font(AppFont.caption)
                                .foregroundStyle(Palette.inkSecondary)
                        }
                    }
                    if let song = practiceSong, !lesson.isCheckpoint {
                        Label(loc.t("intro.bpm \(Int(song.bpm))"), systemImage: "metronome.fill")
                            .font(AppFont.caption)
                            .foregroundStyle(Palette.inkSecondary)
                    }

                    if lesson.isCheckpoint, let song = practiceSong {
                        songCard(song)
                    }
                    if !chordIDs.isEmpty {
                        section(loc.t("intro.chords")) {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 12)], spacing: 12) {
                                ForEach(chordIDs, id: \.self) { id in
                                    if let shape = ChordLibrary.shape(for: id) {
                                        ChordDiagramView(shape: shape)
                                            .frame(height: 124)
                                            .tactileCard(padding: 8)
                                    }
                                }
                            }
                            Text(loc.t("intro.fingers"))
                                .font(AppFont.caption)
                                .foregroundStyle(Palette.inkSecondary)
                        }
                    }
                    if let pattern = firstPattern {
                        section(loc.t("intro.pattern")) {
                            StrumPatternView(strums: pattern)
                                .frame(maxWidth: .infinity)
                                .tactileCard()
                        }
                    }
                    if let notes = practiceSong?.noteEvents, !notes.isEmpty {
                        section(loc.t("intro.tab")) {
                            TabPreview(notes: Array(notes.sorted { $0.beat < $1.beat }.prefix(12)),
                                       tuning: practiceSong?.tuning ?? .standard)
                                .frame(height: 130)
                                .tactileCard(padding: 10)
                        }
                    }
                }
                .padding(20)
            }
            Button(lesson.isCheckpoint ? loc.t("intro.startSong") : loc.t("common.start"), action: onStart)
                .buttonStyle(.tactile(lesson.isCheckpoint ? .gold : .green))
                .padding(20)
        }
        .background(Palette.background)
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(systemName: lesson.kind.systemImage)
                .font(.system(size: 26, weight: .black))
                .foregroundStyle(tone.onFace)
                .frame(width: 62, height: 62)
                .background(Circle().fill(tone.face))
                .background(Circle().fill(tone.shadow).offset(y: 4))
            VStack(alignment: .leading, spacing: 4) {
                Text(loc.t(key: lesson.kind.titleKey))
                    .font(AppFont.caption)
                    .textCase(.uppercase)
                    .foregroundStyle(tone.shadow)
                Text(lesson.isCheckpoint ? (practiceSong?.title ?? "") : loc.t(key: lesson.titleKey))
                    .font(AppFont.title)
                    .foregroundStyle(Palette.ink)
            }
            Spacer()
            StatPill.xp(lesson.xpReward)
        }
    }

    private func songCard(_ song: Song) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(song.artist).font(AppFont.headline).foregroundStyle(Palette.inkSecondary)
            HStack(spacing: 14) {
                Label(loc.t("intro.bpm \(Int(song.bpm))"), systemImage: "metronome.fill")
                Label(loc.t(key: song.tuning.nameKey), systemImage: "tuningfork")
            }
            .font(AppFont.caption)
            .foregroundStyle(Palette.ink)
            if song.tuningID != Tuning.standard.id {
                Label(loc.t("intro.retune"), systemImage: "exclamationmark.triangle.fill")
                    .font(AppFont.caption)
                    .foregroundStyle(Tone.orange.face)
            }
            if !song.arrangementNote.isEmpty {
                Text(song.arrangementNote).font(AppFont.caption).foregroundStyle(Palette.inkSecondary)
            }
        }
        .tactileCard(.gold)
    }

    private var firstPattern: [Strum]? {
        guard let events = practiceSong?.chordEvents, !events.isEmpty else { return nil }
        // The most complex one-bar pattern in the chart: the one worth learning.
        let bars = events.map { event in event.strums.filter { $0.offset < 4 } }
        return bars.max { $0.count < $1.count }
    }

    /// One numbered mini-lesson card: icon, a couple of sentences, and an optional drawing.
    private func guideCard(_ page: TheoryPage, number: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    Circle().fill(tone.face)
                    Image(systemName: page.systemImage)
                        .font(.system(size: 16, weight: .black))
                        .foregroundStyle(tone.onFace)
                }
                .frame(width: 36, height: 36)
                .overlay(alignment: .topTrailing) {
                    Text(verbatim: "\(number)")
                        .font(AppFont.fixed(11, weight: .black))
                        .foregroundStyle(.white)
                        .frame(width: 17, height: 17)
                        .background(Circle().fill(tone.shadow))
                        .offset(x: 5, y: -5)
                }
                Text(loc.t(key: page.textKey))
                    .font(AppFont.body)
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let illustration = page.illustration {
                TheoryIllustrationView(illustration: illustration)
            }
        }
        .tactileCard(padding: 14)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(AppFont.headline).foregroundStyle(Palette.ink)
            content()
        }
    }
}

/// Six-line tablature preview (high e on top, as in printed tabs).
struct TabPreview: View {
    let notes: [NoteEvent]
    let tuning: Tuning

    var body: some View {
        Canvas { context, size in
            let labelWidth: CGFloat = 22
            let rowGap = size.height / 6
            let firstBeat = notes.first?.beat ?? 0
            let span = max(1, (notes.last.map { $0.beat + $0.durationBeats } ?? 1) - firstBeat)
            let usable = size.width - labelWidth - 16

            for row in 0..<6 {
                let string = 5 - row                       // row 0 = high e
                let y = rowGap * (CGFloat(row) + 0.5)
                var line = Path()
                line.move(to: CGPoint(x: labelWidth, y: y))
                line.addLine(to: CGPoint(x: size.width - 4, y: y))
                context.stroke(line, with: .color(Palette.inkSecondary.opacity(0.5)), lineWidth: 1.5)
                context.draw(Text(verbatim: tuning.stringNames[string]).font(AppFont.fixed(12, weight: .heavy))
                                .foregroundColor(Palette.inkSecondary),
                             at: CGPoint(x: 9, y: y))
            }
            for note in notes {
                let row = 5 - note.string
                let x = labelWidth + 10 + CGFloat((note.beat - firstBeat) / span) * usable
                let y = rowGap * (CGFloat(row) + 0.5)
                let circle = CGRect(x: x - 11, y: y - 11, width: 22, height: 22)
                context.fill(Path(ellipseIn: circle), with: .color(Tone.blue.face))
                context.draw(Text(verbatim: "\(note.fret)").font(AppFont.fixed(12, weight: .black)).foregroundColor(.white),
                             at: CGPoint(x: x, y: y))
            }
        }
        .accessibilityLabel(Text(verbatim: notes.map { "\(6 - $0.string):\($0.fret)" }.joined(separator: " ")))
    }
}
