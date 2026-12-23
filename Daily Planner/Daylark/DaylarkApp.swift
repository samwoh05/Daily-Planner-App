import SwiftUI

@main
struct DaylarkApp: App {
    var body: some Scene {
        WindowGroup {
            PlannerView()
                .ignoresSafeArea()
                .background(Color("LaunchSky").ignoresSafeArea())
        }
    }
}
