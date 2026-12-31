import Foundation
import Combine

/// Service for managing user onboarding state
@MainActor
class OnboardingService: ObservableObject {
    @Published var hasCompletedOnboarding: Bool = false

    #if DEBUG
    static var motionQA: Bool {
        ProcessInfo.processInfo.arguments.contains("--qa-cardoncue-motion")
    }
    #else
    static let motionQA = false
    #endif

    private let onboardingCompletedKey = "hasCompletedOnboarding"

    init() {
        // Load onboarding status from UserDefaults
        if Self.motionQA {
            hasCompletedOnboarding = ProcessInfo.processInfo.arguments.contains("--qa-cardoncue-returning")
            return
        }
        hasCompletedOnboarding = UserDefaults.standard.bool(forKey: onboardingCompletedKey)
    }

    /// Mark onboarding as completed
    func completeOnboarding() {
        guard !hasCompletedOnboarding else { return }
        hasCompletedOnboarding = true
        guard !KeychainService.usesTemporaryLibrary else { return }
        UserDefaults.standard.set(true, forKey: onboardingCompletedKey)
        UserDefaults.standard.synchronize()
    }

    /// Reset onboarding (useful for testing or user preference)
    func resetOnboarding() {
        hasCompletedOnboarding = false
        UserDefaults.standard.removeObject(forKey: onboardingCompletedKey)
        UserDefaults.standard.synchronize()
    }
}
