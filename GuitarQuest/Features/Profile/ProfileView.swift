import SwiftUI
import SwiftData

struct ProfileView: View {
    @Environment(LocalizationManager.self) private var loc
    @Query private var progressRows: [UserProgress]
    @Query(sort: \Song.title) private var songs: [Song]
    @State private var viewModel = ProfileViewModel()
    @AppStorage(Haptics.enabledKey) private var hapticsEnabled = true

    private var progress: UserProgress? { progressRows.first }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    hero
                    statsGrid
                    section(loc.t("profile.masteredChords")) { masteredChords }
                    section(loc.t("profile.highScores")) { highScores }
                    section(loc.t("settings.title")) { settings }
                }
                .padding()
            }
            .background(Palette.background)
            .navigationTitle(loc.t("profile.title"))
        }
        .onAppear { viewModel.update(progress: progress, songs: songs) }
        .onChange(of: progress?.masteredChordIDs) { _, _ in viewModel.update(progress: progress, songs: songs) }
        .onChange(of: songs.flatMap(\.scores).count) { _, _ in viewModel.update(progress: progress, songs: songs) }
    }

    // MARK: Sections

    private var hero: some View {
        HStack(spacing: 16) {
            MascotView(mood: (progress?.currentStreak ?? 0) > 0 ? .happy : .encouraging, size: 84)
            VStack(alignment: .leading, spacing: 6) {
                Text(loc.t("streak.days \(progress?.currentStreak ?? 0)"))
                    .font(AppFont.title)
                    .foregroundStyle(Palette.streak.face)
                Text(loc.t("stat.level") + " \(progress?.level ?? 1)")
                    .font(AppFont.headline)
                    .foregroundStyle(Palette.ink)
                ChunkyProgressBar(value: progress?.levelProgress ?? 0, tone: .gold, height: 14)
            }
        }
    }

    private var statsGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            statCard(icon: "flame.fill", tone: .orange, value: progress?.longestStreak ?? 0, label: loc.t("stat.streak"))
            statCard(icon: "bolt.fill", tone: .gold, value: progress?.xp ?? 0, label: loc.t("stat.xp"))
            statCard(icon: "heart.fill", tone: .coral, value: progress?.hearts ?? 0, label: loc.t("stat.hearts"))
            statCard(icon: "hand.raised.fingers.spread.fill", tone: .blue,
                     value: progress?.masteredChordIDs.count ?? 0, label: loc.t("stat.chords"))
        }
    }

    private func statCard(icon: String, tone: Tone, value: Int, label: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 22, weight: .black))
                .foregroundStyle(tone.face)
            VStack(alignment: .leading, spacing: 0) {
                Text(value, format: .number)
                    .font(AppFont.title)
                    .foregroundStyle(Palette.ink)
                    .contentTransition(.numericText(value: Double(value)))
                Text(label)
                    .font(AppFont.caption)
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .tactileCard(padding: 12)
    }

    @ViewBuilder
    private var masteredChords: some View {
        if viewModel.masteredChords.isEmpty {
            Text(loc.t("profile.noChords"))
                .font(AppFont.body)
                .foregroundStyle(Palette.inkSecondary)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(viewModel.masteredChords) { shape in
                        ChordDiagramView(shape: shape)
                            .frame(width: 80, height: 110)
                            .tactileCard(padding: 8)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    @ViewBuilder
    private var highScores: some View {
        if viewModel.highScores.isEmpty {
            Text(loc.t("profile.noScores"))
                .font(AppFont.body)
                .foregroundStyle(Palette.inkSecondary)
        } else {
            VStack(spacing: 10) {
                ForEach(viewModel.highScores) { row in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.title).font(AppFont.headline).foregroundStyle(Palette.ink)
                            Text(row.artist).font(AppFont.caption).foregroundStyle(Palette.inkSecondary)
                        }
                        Spacer()
                        StarsView(stars: row.stars)
                        Text(row.score, format: .number)
                            .font(AppFont.headline)
                            .foregroundStyle(Tone.gold.shadow)
                    }
                    .tactileCard(padding: 12)
                }
            }
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(loc.t("settings.language"))
                .font(AppFont.headline)
                .foregroundStyle(Palette.ink)
            HStack(spacing: 12) {
                ForEach(AppLanguage.allCases) { language in
                    let selected = loc.language == language
                    Button {
                        loc.setLanguage(language)   // instant switch, no restart
                        Haptics.select()
                    } label: {
                        HStack(spacing: 8) {
                            Text(verbatim: language.flag)
                            Text(verbatim: language.nativeName)
                        }
                    }
                    .buttonStyle(.tactile(selected ? .blue : .neutral, kind: selected ? .filled : .outlined))
                }
            }
            Toggle(isOn: $hapticsEnabled) {
                Text(loc.t("settings.haptics")).font(AppFont.headline).foregroundStyle(Palette.ink)
            }
            .tint(Tone.green.face)
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(AppFont.title)
                .foregroundStyle(Palette.ink)
            content()
        }
    }
}

struct StarsView: View {
    let stars: Int
    var size: CGFloat = 16

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<3, id: \.self) { index in
                Image(systemName: "star.fill")
                    .font(.system(size: size, weight: .black))
                    .foregroundStyle(index < stars ? Tone.gold.face : Tone.locked.face)
            }
        }
    }
}
