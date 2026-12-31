import Foundation
import Testing
@testable import nutriplanr

struct MealScheduleTests {
    @Test func oneMealChoiceSurvivesSavedProfileAndReachesPlanner() throws {
        var user = User()
        user.mealTiming.selectPreset(.omad)
        user.mealTiming.selectSingleSlot(.dinner)
        let saved = try JSONDecoder().decode(User.self, from: JSONEncoder().encode(user))
        #expect(saved.mealTiming.preset == .omad)
        #expect(saved.mealTiming.enabledSlots == [.dinner])
        let request = WeeklyPlanner.Request(confirmedProfile: saved)
        #expect(request.slots == [.dinner])
        #if DEBUG
        let week = try WeeklyPlanner.generate(request, catalog: DevelopmentRecipeCatalog.load())
        #expect(week.days.count == 7)
        #expect(week.days.allSatisfy { $0.meals.map(\.slot) == [.dinner] })
        #endif
    }

    @Test func leavingOneMealRestoresExplicitInclusionsEvenAfterReload() throws {
        var timing = MealTiming()
        timing.selectPreset(.custom)
        timing.setIncluded(.lunch, false)
        timing.setIncluded(.snack, false)
        timing.selectPreset(.omad)
        #expect(timing.enabledSlots == [.breakfast])
        timing.selectSingleSlot(.dinner)
        timing = try JSONDecoder().decode(MealTiming.self, from: JSONEncoder().encode(timing))
        timing.selectPreset(.fourteenTen)
        #expect(timing.enabledSlots == [.breakfast, .dinner])
        timing.setIncluded(.breakfast, false)
        timing.selectPreset(.custom)
        #expect(timing.enabledSlots == [.dinner])
        timing.selectPreset(.omad)
        #expect(timing.enabledSlots == [.dinner])
    }

    @Test func customTimesAndSinglePickerSurviveSwitches() throws {
        var timing = MealTiming()
        let a = Date(timeIntervalSinceReferenceDate: 7200)
        let b = Date(timeIntervalSinceReferenceDate: 36000)
        timing.selectPreset(.custom)
        timing.setTime(a, for: .breakfast)
        timing.setIncluded(.snack, false)
        timing.selectPreset(.omad)
        timing.setTime(b, for: .lunch)
        timing.selectSingleSlot(.dinner)
        #expect(timing.time(for: .dinner) == b)
        timing.setTime(b, for: .breakfast) // Simulate another preset's clock values.
        timing.selectPreset(.custom)
        #expect(timing.time(for: .breakfast) == a)
        #expect(!timing.isIncluded(.snack))
        let saved = try JSONDecoder().decode(MealTiming.self, from: JSONEncoder().encode(timing))
        #expect(saved.time(for: .breakfast) == a)
        #expect(saved.enabledSlots == [.breakfast, .lunch, .dinner])
    }

    @Test func legacyMatchingTimesDoNotInventOneMealOrNewPreferences() throws {
        var legacy = MealTiming()
        legacy.includeSnacks = false
        let sameTime = Date(timeIntervalSinceReferenceDate: 50400)
        for slot in MealTiming.Slot.allCases { legacy.setTime(sameTime, for: slot) }
        let json = try JSONEncoder().encode(legacy)
        let raw = try #require(JSONSerialization.jsonObject(with: json) as? [String: Any])
        #expect(raw["preset"] == nil && raw["multiMealSlots"] == nil)
        let result = try JSONDecoder().decode(MealTiming.self, from: json)
        #expect(result.preset == nil)
        #expect(result.enabledSlots == [.breakfast, .lunch, .dinner])
    }
}
