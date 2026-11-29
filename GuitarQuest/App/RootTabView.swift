import SwiftUI
import SwiftData

enum AppTab: Hashable {
    case learn, songbook, tuner, profile
}

struct RootTabView: View {
    @Environment(LocalizationManager.self) private var loc
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @State private var selection: AppTab = .learn

    var body: some View {
        TabView(selection: $selection) {
            LearnPathView()
                .tabItem { Label(loc.t("tab.learn"), systemImage: "house.fill") }
                .tag(AppTab.learn)

            SongbookView()
                .tabItem { Label(loc.t("tab.songbook"), systemImage: "music.note.list") }
                .tag(AppTab.songbook)

            TunerView()
                .tabItem { Label(loc.t("tab.tuner"), systemImage: "tuningfork") }
                .tag(AppTab.tuner)

            ProfileView()
                .tabItem { Label(loc.t("tab.profile"), systemImage: "person.crop.circle.fill") }
                .tag(AppTab.profile)
        }
        .tint(Tone.green.face)
        .onChange(of: selection) { _, _ in Haptics.select() }
        .onAppear {
            SeedDataService.seedIfNeeded(in: context)
            ProgressRepository.current(in: context).refresh()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { ProgressRepository.current(in: context).refresh() }
        }
    }
}
