import ExtensionFoundation
import SwiftUI

extension AppExtensionPoint {
    @Definition
    static var stockfishAnalysis: AppExtensionPoint {
        Name("com.edmundmeyers.mobilestockfish.analysis")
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
