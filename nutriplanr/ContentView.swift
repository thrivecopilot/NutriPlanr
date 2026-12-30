//
//  ContentView.swift
//  nutriplanr
//
//  Created by Dave Mathew on 8/31/25.
//

import SwiftUI

struct ContentView: View {
    @EnvironmentObject var appStateManager: AppStateManager
    
    var body: some View {
        Group {
            switch appStateManager.destination {
            case .home:
                HomeView()
            case .recovery:
                ProfileRecoveryView()
            case .onboarding:
                OnboardingFlowView()
            }
        }
    }
}

#Preview {
    ContentView()
        .environmentObject(AppStateManager())
}
