import SwiftUI

@main
struct AmigaBoingApp: App {
    var body: some Scene {
        WindowGroup {
            BoingSceneView()
                .ignoresSafeArea()
                .onAppear {
                    UIApplication.shared.isIdleTimerDisabled = true
                }
        }
    }
}
