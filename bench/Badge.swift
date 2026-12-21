extension Badge {
    func syncTestLabRunningState() {
        let running = NSRunningApplication
            .runningApplications(withBundleIdentifier: Self.testerBundleID)
            .contains { !$0.isTerminated }
        if isTestLabRunning != running {
            isTestLabRunning = running
        }
    }

    func desiredPollInterval() -> TimeInterval {
        if !isWindowVisible {
            return 5.0 // Ultra-low-power background watchdog (0 SwiftUI updates when steady)
        }
        return allReady ? 1.5 : 0.6
    }

    func refresh(forceNotify: Bool) {
        #if RUST_PANEL
        let observing = testerLaunchObserver != nil && testerTerminateObserver != nil
        if panel_refresh_badge(isWindowVisible, forceNotify, observing) {
            syncTestLabRunningState()
        }
        #else
        syncTestLabRunningState()
        #endif
    }
}
