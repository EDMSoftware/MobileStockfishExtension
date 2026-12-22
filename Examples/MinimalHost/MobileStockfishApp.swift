import ExtensionFoundation
import SwiftUI

extension AppExtensionPoint {
    @Definition
    static var stockfishAnalysis: AppExtensionPoint {
        Name(MSEExtensionPoint.name)
        UserInterface(false)
    }
}

@main
struct MobileStockfishApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
