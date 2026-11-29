import SwiftUI
import SwiftData

/// What a lesson opens into after its intro sheet.
struct LessonDestination: Identifiable {
    enum Kind {
        case theory(Lesson)
        case play(ChordHighwayView.Mode)
    }
    let id = UUID()
    let kind: Kind
}

/// The winding skill tree across all units.
struct LearnPathView: View {
    @Environment(LocalizationManager.self) private var loc
    @Environment(\.modelContext) private var context
    @Query(sort: \LessonUnit.number) private var units: [LessonUnit]
    @Query private var progressRows: [UserProgress]
    @Query private var songs: [Song]

    @State private var introLesson: Lesson?
    @State private var pendingDestination: LessonDestination?
    @State private var destination: LessonDestination?
    @State private var showOutOfHearts = false

    private var progress: UserProgress? { progressRows.first }

    var body: some View {
        let states = ProgressionRules.states(units: units, completed: Set(progress?.completedLessonIDs ?? []))
        let currentID = states.first { $0.value == .current }?.key

        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 34) {
                    ForEach(units) { unit in
                        unitSection(unit, states: states)
                    }
                    MascotSpeechBubble(text: loc.t("learn.more"), mood: .happy, mascotSize: 56)
                        .padding(.bottom, 40)
                }
                .padding(.horizontal)
                .padding(.top, 12)
            }
            .onAppear {
                guard let currentID else { return }
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(250))
                    withAnimation { proxy.scrollTo(currentID, anchor: .center) }
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { header }
        .background(Palette.background)
        .sheet(item: $introLesson, onDismiss: presentPending) { lesson in
            LessonIntroSheet(lesson: lesson,
                             practiceSong: PracticeChartFactory.song(for: lesson, catalog: songs),
                             onStart: { prepareStart(lesson) })
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .fullScreenCover(item: $destination) { destination in
            switch destination.kind {
            case .theory(let lesson): TheoryLessonView(lesson: lesson)
            case .play(let mode): ChordHighwayView(mode: mode)
            }
        }
        .sheet(isPresented: $showOutOfHearts) {
            OutOfHeartsSheet { progress?.refillHearts(); try? context.save() }
                .presentationDetents([.medium])
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(spacing: 8) {
            HStack {
                StatPill.streak(progress?.currentStreak ?? 0)
                Spacer()
                StatPill.xp(progress?.xp ?? 0)
                Spacer()
                Button { if (progress?.hearts ?? 0) < (progress?.maxHearts ?? 5) { showOutOfHearts = true } } label: {
                    StatPill.hearts(progress?.hearts ?? 0)
                }
                .buttonStyle(.plain)
            }
            HStack(spacing: 8) {
                Text(loc.t("learn.dailyGoal"))
                    .font(AppFont.caption)
                    .foregroundStyle(Palette.inkSecondary)
                ChunkyProgressBar(value: progress?.dailyGoalProgress ?? 0, tone: .gold, height: 10)
                Text(verbatim: "\(progress?.todayXP ?? 0)/\(progress?.dailyGoalXP ?? 50)")
                    .font(AppFont.caption)
                    .foregroundStyle(Tone.gold.shadow)
                    .monospacedDigit()
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(.bar)
    }

    // MARK: Units & nodes

    private func unitSection(_ unit: LessonUnit, states: [String: LessonState]) -> some View {
        VStack(spacing: 22) {
            UnitHeaderCard(unit: unit)
            ForEach(Array(unit.sortedLessons.enumerated()), id: \.element.id) { index, lesson in
                let state = states[lesson.id] ?? .locked
                let offset = CGFloat(sin(Double(index) * 0.95)) * 78
                ZStack {
                    VStack(spacing: 6) {
                        LessonNodeView(kind: lesson.kind, state: state, tone: unit.theme.tone,
                                       startLabel: loc.t("common.start")) {
                            introLesson = lesson
                        }
                        Text(caption(for: lesson))
                            .font(AppFont.caption)
                            .foregroundStyle(state == .locked ? Tone.locked.onFace : Palette.ink)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .frame(width: 150)
                    }
                    .offset(x: offset)

                    // Picky cheers next to the lesson you're on, on the opposite side of the curve.
                    if state == .current {
                        MascotView(mood: .encouraging, size: 60)
                            .offset(x: offset > 0 ? offset - 130 : offset + 130, y: -6)
                            .allowsHitTesting(false)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.top, state == .current ? 44 : 0)     // room for the START bubble
                .id(lesson.id)
            }
        }
    }

    private func caption(for lesson: Lesson) -> String {
        if lesson.isCheckpoint, let song = songs.first(where: { $0.id == lesson.songID }) {
            return "\(song.title)\n\(song.artist)"
        }
        return loc.t(key: lesson.titleKey)
    }

    // MARK: Starting lessons

    private func prepareStart(_ lesson: Lesson) {
        guard let progress else { return }
        progress.refresh()
        if !progress.hasHearts {
            introLesson = nil
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(400))
                showOutOfHearts = true
            }
            return
        }
        if lesson.kind == .theory {
            pendingDestination = LessonDestination(kind: .theory(lesson))
        } else if let song = PracticeChartFactory.song(for: lesson, catalog: songs) {
            pendingDestination = LessonDestination(kind: .play(.lesson(lesson, practice: song)))
        }
        introLesson = nil       // the cover is presented once the sheet has finished dismissing
    }

    private func presentPending() {
        guard let pendingDestination else { return }
        self.pendingDestination = nil
        destination = pendingDestination
    }
}

struct UnitHeaderCard: View {
    @Environment(LocalizationManager.self) private var loc
    let unit: LessonUnit

    var body: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text(loc.t("unit.label \(unit.number)"))
                    .font(AppFont.caption)
                    .textCase(.uppercase)
                    .opacity(0.85)
                Text(loc.t(key: unit.titleKey))
                    .font(AppFont.title)
                Text(loc.t(key: unit.subtitleKey))
                    .font(AppFont.body)
                    .opacity(0.9)
            }
            Spacer(minLength: 8)
            Image(systemName: "book.closed.fill")
                .font(.system(size: 26, weight: .black))
                .opacity(0.8)
        }
        .foregroundStyle(unit.theme.tone.onFace)
        .tactileCard(unit.theme.tone, filled: true)
    }
}

private struct OutOfHeartsSheet: View {
    @Environment(LocalizationManager.self) private var loc
    @Environment(\.dismiss) private var dismiss
    var onRefill: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            MascotView(mood: .sad, size: 90)
            Text(loc.t("learn.outOfHearts.title"))
                .font(AppFont.title)
                .foregroundStyle(Tone.coral.face)
            Text(loc.t("learn.outOfHearts.message"))
                .font(AppFont.body)
                .foregroundStyle(Palette.inkSecondary)
                .multilineTextAlignment(.center)
            Button(loc.t("learn.refill")) {
                onRefill()
                Haptics.success()
                dismiss()
            }
            .buttonStyle(.tactile(.coral))
            Button(loc.t("common.close")) { dismiss() }
                .buttonStyle(.tactile(.blue, kind: .outlined))
        }
        .padding(24)
    }
}
