import SwiftUI

@main
struct SmartScanApp: App {
    @StateObject private var viewModel = AppViewModel.bootstrap()

    var body: some Scene {
        WindowGroup("Smart Scan") {
            ContentView(viewModel: viewModel)
                .frame(minWidth: 1200, minHeight: 760)
        }
        .windowResizability(.contentSize)
    }
}
