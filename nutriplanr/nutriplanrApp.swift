//
//  nutriplanrApp.swift
//  nutriplanr
//
//  Created by Dave Mathew on 8/31/25.
//

import SwiftUI
import Foundation

@main
struct nutriplanrApp: App {
    // MARK: - State Management
    @StateObject private var appStateManager = nutriplanrApp.makeAppStateManager()

    @MainActor
    private static func makeAppStateManager() -> AppStateManager {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-weeklyPlanUITest"),
           let defaults = UserDefaults(suiteName: "WeeklyPlanUITest") {
            if arguments.contains("-weeklyPlanUITestReset") {
                defaults.removePersistentDomain(forName: "WeeklyPlanUITest")
                var fixture = User(height: 66, weight: 140, age: 40, primaryGoal: .maintain)
                fixture.id = UUID(uuid: (0, 0, 0, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0, 4))
                fixture.dietaryRestrictions = arguments.contains("-weeklyPlanUITestUnrestricted") ? [] : [.vegan]
                if let data = try? JSONEncoder().encode(fixture) {
                    defaults.set(data, forKey: "userData")
                    defaults.set(true, forKey: "isOnboardingComplete")
                }
            }
            return AppStateManager(defaults: defaults)
        }
        #endif
        return AppStateManager()
    }
    
    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(appStateManager)
        }
    }
}
