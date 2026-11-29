import SwiftUI

/// Outcome of one run, as shown on the scorecard.
struct RunResult: Equatable {
    let score: SessionScore
    let rate: Double
    /// False when the mic was unavailable or nothing was graded (listen-only run).
    let graded: Bool
    let isLesson: Bool
    let passed: Bool
    let heartLost: Bool
    let xp: Int

    static func == (lhs: RunResult, rhs: RunResult) -> Bool {
        lhs.score.points == rhs.score.points && lhs.xp == rhs.xp && lhs.passed == rhs.passed
    }
}

struct ScorecardView: View {
    let result: RunResult
    let songTitle: String
    var onRetry: () -> Void
    var onDone: () -> Void

    @Environment(LocalizationManager.self) private var loc
    @State private var shownStars = 0
    @State private var shownAccuracy = 0.0
    @State private var confetti = 0

    private var stars: Int { result.graded ? result.score.stars : 0 }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                MascotView(mood: mood, size: 120, reactionTrigger: shownStars)
                    .padding(.top, 24)

                VStack(spacing: 6) {
                    Text(title)
                        .font(AppFont.display)
                        .foregroundStyle(titleTone.face)
                        .multilineTextAlignment(.center)
                    Text(verbatim: songTitle)
                        .font(AppFont.headline)
                        .foregroundStyle(Palette.inkSecondary)
                }

                HStack(spacing: 14) {
                    ForEach(0..<3, id: \.self) { index in
                        Image(systemName: "star.fill")
                            .font(.system(size: index == 1 ? 58 : 46, weight: .black))
                            .foregroundStyle(index < shownStars ? Tone.gold.face : Tone.locked.face)
                            .shadow(color: index < shownStars ? Tone.gold.shadow : .clear, radius: 0, y: 4)
                            .scaleEffect(index < shownStars ? 1 : 0.8)
                            .offset(y: index == 1 ? -10 : 0)
                            .animation(.spring(response: 0.35, dampingFraction: 0.45), value: shownStars)
                    }
                }

                HStack(spacing: 12) {
                    statCard(icon: "target", tone: .green, label: loc.t("score.accuracy")) {
                        Text(shownAccuracy, format: .percent.precision(.fractionLength(0)))
                            .contentTransition(.numericText(value: shownAccuracy))
                    }
                    statCard(icon: "flame.fill", tone: .orange, label: loc.t("score.maxCombo")) {
                        Text(result.score.combo.maxCombo, format: .number)
                    }
                    statCard(icon: "bolt.fill", tone: .gold, label: loc.t("score.xp")) {
                        Text(verbatim: "+\(result.xp)")
                    }
                }

                if result.graded {
                    HStack(spacing: 8) {
                        ForEach([HitRating.perfect, .good, .almost, .wrongChord, .miss], id: \.self) { rating in
                            VStack(spacing: 2) {
                                Text(result.score.count(rating), format: .number)
                                    .font(AppFont.fixed(20, weight: .black))
                                Text(loc.t(key: rating.titleKey))
                                    .font(AppFont.fixed(9, weight: .heavy))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.6)
                            }
                            .foregroundStyle(rating.tone.face)
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .tactileCard(padding: 12)
                }

                if result.rate < 0.99 {
                    Label(loc.t("score.reducedTempo \(Int((result.rate * 100).rounded()))"), systemImage: "tortoise.fill")
                        .font(AppFont.caption)
                        .foregroundStyle(Palette.inkSecondary)
                }
                if !result.graded {
                    MascotSpeechBubble(text: loc.t("score.noMic"), mood: .thinking, mascotSize: 48)
                } else if result.heartLost {
                    Label(loc.t("score.heartLost"), systemImage: "heart.slash.fill")
                        .font(AppFont.headline)
                        .foregroundStyle(Tone.coral.face)
                }

                VStack(spacing: 12) {
                    Button(loc.t("common.continue"), action: onDone)
                        .buttonStyle(.tactile(result.passed || !result.isLesson ? .green : .blue))
                    Button(loc.t("score.retry"), action: onRetry)
                        .buttonStyle(.tactile(.blue, kind: .outlined))
                }
                .padding(.top, 8)
            }
            .padding(24)
        }
        .background(Palette.background.ignoresSafeArea())
        .confetti(trigger: confetti)
        .task { await reveal() }
    }

    private func reveal() async {
        try? await Task.sleep(for: .milliseconds(350))
        if stars > 0 { confetti += 1 }
        for star in 0..<stars {
            try? await Task.sleep(for: .milliseconds(380))
            shownStars = star + 1
            Haptics.thump()
        }
        withAnimation(.easeOut(duration: 0.9)) { shownAccuracy = result.graded ? result.score.accuracy : 0 }
    }

    private var title: String {
        if result.isLesson { return result.passed ? loc.t("score.passed") : loc.t("score.failed") }
        return loc.t("score.title")
    }

    private var titleTone: Tone {
        if result.isLesson && !result.passed { return .coral }
        return stars == 3 ? .gold : .green
    }

    private var mood: MascotMood {
        switch stars {
        case 3: .ecstatic
        case 2: .happy
        case 1: .encouraging
        default: result.graded ? .sad : .thinking
        }
    }

    private func statCard<Value: View>(icon: String, tone: Tone, label: String, @ViewBuilder value: () -> Value) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .black))
                .foregroundStyle(tone.face)
            value()
                .font(AppFont.fixed(22, weight: .black))
                .foregroundStyle(Palette.ink)
            Text(label)
                .font(AppFont.fixed(11, weight: .heavy))
                .foregroundStyle(Palette.inkSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .tactileCard(tone, padding: 12)
    }
}
