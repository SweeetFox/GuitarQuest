import SwiftUI
import SwiftData

/// Card-by-card theory lesson with a final quiz. A wrong answer costs a heart, Duolingo-style.
struct TheoryLessonView: View {
    let lesson: Lesson

    @Environment(LocalizationManager.self) private var loc
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var progressRows: [UserProgress]

    @State private var pageIndex = 0
    @State private var answers: [String] = []
    @State private var selected: String?
    @State private var banner: BannerContent?
    @State private var finished = false
    @State private var confetti = 0

    private var pages: [TheoryPage] { TheoryContent.pages(for: lesson.id) }
    private var quiz: TheoryQuiz? { TheoryContent.quiz(for: lesson.id) }
    private var stepCount: Int { pages.count + (quiz == nil ? 0 : 1) }
    private var isQuiz: Bool { pageIndex >= pages.count }

    var body: some View {
        VStack(spacing: 20) {
            HStack(spacing: 12) {
                Button { dismiss() } label: { Image(systemName: "xmark") }
                    .buttonStyle(TactileIconButtonStyle(size: 40))
                ChunkyProgressBar(value: Double(pageIndex + (finished ? 1 : 0)) / Double(max(1, stepCount)), tone: .green)
                StatPill.hearts(progressRows.first?.hearts ?? 0)
            }

            Spacer(minLength: 0)
            if isQuiz, let quiz {
                quizView(quiz)
            } else if pageIndex < pages.count {
                ScrollView {
                    pageView(pages[pageIndex])
                        .padding(.vertical, 8)
                }
                .scrollBounceBehavior(.basedOnSize)
                .id(pageIndex)
                    .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                            removal: .move(edge: .leading).combined(with: .opacity)))
            }
            Spacer(minLength: 0)

            if !isQuiz {
                Button(loc.t("common.continue")) { advance() }
                    .buttonStyle(.tactile(.green))
            } else if banner == nil {
                Button(loc.t("quiz.check")) { check() }
                    .buttonStyle(.tactile(.green))
                    .disabled(selected == nil)
            }
        }
        .padding(20)
        .background(Palette.background.ignoresSafeArea())
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: pageIndex)
        .mascotBanner(item: $banner) { content in
            if content.kind == .success { complete() } else { selected = nil }
        }
        .confetti(trigger: confetti)
        .onAppear {
            if answers.isEmpty, let quiz { answers = quiz.answerKeys.shuffled() }
        }
    }

    private func pageView(_ page: TheoryPage) -> some View {
        let iconSize: CGFloat = page.illustration == nil ? 120 : 84
        return VStack(spacing: 24) {
            Image(systemName: page.systemImage)
                .font(.system(size: iconSize * 0.45, weight: .black))
                .foregroundStyle(.white)
                .frame(width: iconSize, height: iconSize)
                .background(Circle().fill(Tone.green.face))
                .background(Circle().fill(Tone.green.shadow).offset(y: 6))
            Text(loc.t(key: page.textKey))
                .font(AppFont.rounded(.title3, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let illustration = page.illustration {
                TheoryIllustrationView(illustration: illustration)
                    .tactileCard(padding: 12)
            }
            if page.showsTabExample {
                TabPreview(notes: PracticeChartFactory.sevenNationArmyRiff.map {
                    NoteEvent(beat: $0.beat, durationBeats: $0.length, string: $0.string, fret: $0.fret)
                }, tuning: .standard)
                .frame(height: 130)
                .tactileCard(padding: 10)
            }
        }
    }

    private func quizView(_ quiz: TheoryQuiz) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            MascotSpeechBubble(text: loc.t(key: quiz.questionKey), mood: .thinking, mascotSize: 64)
            ForEach(answers, id: \.self) { key in
                let isSelected = selected == key
                Button(loc.t(key: key)) {
                    selected = key
                    Haptics.select()
                }
                .buttonStyle(.tactile(isSelected ? .blue : .neutral, kind: isSelected ? .filled : .outlined))
                .disabled(banner != nil)
            }
        }
    }

    private func advance() {
        if pageIndex + 1 < pages.count || quiz != nil {
            pageIndex += 1
        } else {
            complete()
        }
    }

    private func check() {
        guard let quiz, let selected else { return }
        if selected == quiz.answerKeys.first {
            confetti += 1
            banner = BannerContent(kind: .success, title: loc.t("quiz.correct"), message: nil,
                                   buttonTitle: loc.t("common.continue"))
        } else {
            let progress = ProgressRepository.current(in: context)
            progress.loseHeart()
            try? context.save()
            let outOfHearts = !progress.hasHearts
            banner = BannerContent(kind: .failure, title: loc.t("quiz.wrong"),
                                   message: loc.t(key: quiz.answerKeys[0]),
                                   buttonTitle: outOfHearts ? loc.t("common.close") : loc.t("score.retry"))
            if outOfHearts {
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(1.5))
                    dismiss()
                }
            }
        }
    }

    private func complete() {
        guard !finished else { return }
        finished = true
        ProgressRepository.current(in: context).complete(lesson)
        try? context.save()
        Haptics.success()
        dismiss()
    }
}
