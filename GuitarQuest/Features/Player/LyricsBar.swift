import SwiftUI

/// Karaoke lyrics: the current line fills gold left-to-right over its duration, with the next line dimmed below.
struct LyricsBar: View {
    let lyrics: [LyricLine]
    let beat: Double

    var body: some View {
        // Show a line slightly before it starts, so the singer can read ahead.
        let lookAhead = beat + 0.5
        let index = lyrics.lastIndex { $0.beat <= lookAhead }
        let current = index.map { lyrics[$0] }.flatMap { beat < $0.endBeat + 1 ? $0 : nil }
        let nextIndex = index.map { $0 + 1 } ?? 0
        let next = nextIndex < lyrics.count ? lyrics[nextIndex] : nil

        VStack(spacing: 6) {
            if let current {
                KaraokeLine(text: current.text,
                            progress: (beat - current.beat) / max(0.25, current.endBeat - current.beat))
            } else {
                Text(verbatim: "♪")
                    .font(AppFont.fixed(22, weight: .heavy))
                    .foregroundStyle(.white.opacity(0.35))
            }
            Text(verbatim: next?.text ?? " ")
                .font(AppFont.fixed(15, weight: .bold))
                .foregroundStyle(.white.opacity(0.4))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }
}

struct KaraokeLine: View {
    let text: String
    let progress: Double

    var body: some View {
        let clamped = min(1, max(0, progress))
        Text(verbatim: text)
            .font(AppFont.fixed(22, weight: .heavy))
            .foregroundStyle(.white.opacity(0.55))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .overlay {
                Text(verbatim: text)
                    .font(AppFont.fixed(22, weight: .heavy))
                    .foregroundStyle(Tone.gold.face)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .mask {
                        GeometryReader { geometry in
                            Rectangle()
                                .frame(width: geometry.size.width * clamped)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
            }
    }
}
