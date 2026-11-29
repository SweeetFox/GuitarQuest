import SwiftUI

/// Interactive showcase of every Phase 2 component. Open in Xcode Previews.
struct DesignSystemGallery: View {
    @Environment(LocalizationManager.self) private var loc
    @State private var mood: MascotMood = .idle
    @State private var reaction = 0
    @State private var confettiTrigger = 0
    @State private var banner: BannerContent?
    @State private var session = SessionScore()
    @State private var lastRating: HitRating?
    @State private var progress = 0.35

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                group("Mascot") {
                    HStack {
                        Spacer()
                        MascotView(mood: mood, size: 130, reactionTrigger: reaction)
                        Spacer()
                    }
                    Picker("Mood", selection: $mood) {
                        ForEach(MascotMood.allCases, id: \.self) { Text(verbatim: $0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    MascotSpeechBubble(text: loc.t("mascot.greeting"))
                }

                group("Buttons") {
                    Button(loc.t("common.continue")) { reaction += 1 }.buttonStyle(.tactile(.green))
                    Button(loc.t("common.start")) {}.buttonStyle(.tactile(.blue))
                    Button(loc.t("common.checkpoint")) { confettiTrigger += 1 }.buttonStyle(.tactile(.gold))
                    Button("Skip") {}.buttonStyle(.tactile(.blue, kind: .outlined))
                    Button(loc.t("common.locked")) {}.buttonStyle(.tactile()).disabled(true)
                    HStack {
                        Button { } label: { Image(systemName: "xmark") }.buttonStyle(TactileIconButtonStyle())
                        Button { } label: { Image(systemName: "speaker.wave.2.fill") }.buttonStyle(TactileIconButtonStyle(tone: .blue))
                        Button { } label: { Image(systemName: "pause.fill") }.buttonStyle(TactileIconButtonStyle(tone: .gold))
                    }
                }

                group("Stats & progress") {
                    HStack {
                        StatPill.streak(12); Spacer(); StatPill.xp(session.points); Spacer(); StatPill.hearts(4)
                    }
                    ChunkyProgressBar(value: progress)
                    Slider(value: $progress)
                }

                group("Path nodes") {
                    HStack(spacing: 18) {
                        LessonNodeView(kind: .chordDrill, state: .completed, tone: .green)
                        LessonNodeView(kind: .strumming, state: .current, tone: .blue, startLabel: loc.t("common.start"))
                        LessonNodeView(kind: .chordDrill, state: .locked)
                        LessonNodeView(kind: .songCheckpoint, state: .locked)
                    }
                    .padding(.top, 50)
                }

                group("Chord diagrams") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(["Em", "Am", "C", "G", "D", "F", "Bm", "E5", "C#5", "F5 (Drop D)"], id: \.self) { id in
                                if let shape = ChordLibrary.shape(for: id) {
                                    ChordDiagramView(shape: shape, highlightedStrings: id == "F" ? [3] : [])
                                        .frame(width: 90, height: 120)
                                        .tactileCard(padding: 8)
                                }
                            }
                        }
                    }
                    ChordDiagramView(shape: ChordLibrary.shape(for: "Am")!, style: .compact, ink: .white, dotColor: Tone.gold.face)
                        .frame(width: 60, height: 60)
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Palette.highway))
                }

                group("Rhythm feedback") {
                    StrumPatternView(strums: StrumPatterns.folk, activeBeat: 1.5)
                    HStack {
                        ComboBadge(combo: session.combo.combo, multiplier: session.combo.multiplier, label: loc.t("combo.label"))
                        Spacer()
                        if let lastRating {
                            HitRatingLabel(rating: lastRating, title: loc.t(key: lastRating.titleKey), points: lastRating.basePoints)
                                .id(session.totalJudged)   // re-trigger pop animation
                        }
                    }
                    .frame(height: 70)
                    HStack {
                        ForEach(HitRating.allCases, id: \.self) { rating in
                            Button(rating.rawValue.prefix(4)) { simulate(rating) }
                                .buttonStyle(.tactile(rating.tone, fullWidth: true))
                        }
                    }
                }
            }
            .padding()
        }
        .background(Palette.background)
        .confetti(trigger: confettiTrigger)
        .mascotBanner(item: $banner)
    }

    private func simulate(_ rating: HitRating) {
        session.record(rating)
        lastRating = rating
        mood = MascotMood(rating: rating)
        reaction += 1
        switch rating {
        case .perfect:
            Haptics.thump()
            if session.combo.combo > 0 && session.combo.combo % 10 == 0 { confettiTrigger += 1 }
        case .good:
            Haptics.tap()
        case .almost:
            banner = BannerContent(kind: .warning, title: loc.t("rating.almost"), message: loc.t("mascot.almost"),
                                   buttonTitle: loc.t("common.continue"))
        case .wrongChord, .miss:
            banner = BannerContent(kind: .failure, title: loc.t(key: rating.titleKey), message: loc.t("mascot.wrong"),
                                   buttonTitle: loc.t("common.continue"))
        }
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(verbatim: title).font(AppFont.title).foregroundStyle(Palette.ink)
            content()
        }
    }
}

#Preview("Design System — EN") {
    DesignSystemGallery().environment(LocalizationManager(language: .english))
}

#Preview("Design System — RU") {
    DesignSystemGallery().environment(LocalizationManager(language: .russian))
}
