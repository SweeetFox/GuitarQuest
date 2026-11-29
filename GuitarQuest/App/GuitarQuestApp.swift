import SwiftUI
import SwiftData

@main
struct GuitarQuestApp: App {
    @State private var localization = LocalizationManager()

    private let container: ModelContainer = {
        let schema = Schema([UserProgress.self, Song.self, SongScore.self, LessonUnit.self, Lesson.self])
        do {
            return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema))
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
    }()

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environment(localization)
                .environment(\.locale, localization.locale)   // number/date formatting follows the in-app language
                .fontDesign(.rounded)
        }
        .modelContainer(container)
    }
}
