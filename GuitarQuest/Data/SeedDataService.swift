import Foundation
import SwiftData

/// Idempotent seeding, run on every launch:
/// • inserts catalog songs that are missing,
/// • refreshes built-in charts from the catalog (unless the user replaced the chart),
/// • adds lessons and units that newer versions introduced, keeping their order up to date.
/// Progress, scores, imported stems and imported lyrics are never touched.
@MainActor
enum SeedDataService {
    static func seedIfNeeded(in context: ModelContext) {
        seedSongs(in: context)
        seedCurriculum(in: context)
        _ = ProgressRepository.current(in: context)
        do { try context.save() } catch { print("⚠️ Seed save failed: \(error)") }
    }

    private static func seedSongs(in context: ModelContext) {
        let stored = (try? context.fetch(FetchDescriptor<Song>())) ?? []
        let byID = Dictionary(stored.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for fresh in SongCatalog.makeSongs() {
            if let existing = byID[fresh.id] {
                if !existing.isCustom && !existing.chartEditedByUser {
                    existing.refreshChart(from: fresh)
                }
            } else {
                context.insert(fresh)
            }
        }
    }

    private static func seedCurriculum(in context: ModelContext) {
        let units = (try? context.fetch(FetchDescriptor<LessonUnit>())) ?? []
        let lessons = (try? context.fetch(FetchDescriptor<Lesson>())) ?? []
        let lessonsByID = Dictionary(lessons.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        for blueprint in Curriculum.units {
            let unit: LessonUnit
            if let existing = units.first(where: { $0.number == blueprint.number }) {
                unit = existing
            } else {
                unit = LessonUnit(number: blueprint.number, titleKey: blueprint.titleKey,
                                  subtitleKey: blueprint.subtitleKey, theme: blueprint.theme)
                context.insert(unit)
            }
            for (order, item) in blueprint.lessons.enumerated() {
                if let existing = lessonsByID[item.id] {
                    existing.order = order
                    // Lessons can move between units across versions (e.g. "u1.hold" → Unit 0).
                    if existing.unit?.number != blueprint.number { existing.unit = unit }
                } else {
                    let lesson = Lesson(id: item.id, order: order, titleKey: item.titleKey, kind: item.kind,
                                        xpReward: item.xp, chordIDs: item.chords, songID: item.songID)
                    context.insert(lesson)
                    lesson.unit = unit
                }
            }
        }
    }
}
