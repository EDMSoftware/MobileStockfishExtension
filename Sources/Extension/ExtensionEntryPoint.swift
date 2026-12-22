import ExtensionFoundation
import Foundation

@main
struct MobileStockfishExtension: AppExtension {
    init() {
        NSLog("MobileStockfishExtension initialized in process %d", ProcessInfo.processInfo.processIdentifier)
    }

    @AppExtensionPoint.Bind
    var boundAppExtensionPoint: AppExtensionPoint {
        AppExtensionPoint.Identifier(
            host: MSEExtensionPoint.hostBundleIdentifier,
            name: MSEExtensionPoint.name
        )
    }

    var configuration: some AppExtensionConfiguration {
        AnalysisConfiguration()
    }
}

struct AnalysisConfiguration: AppExtensionConfiguration {
    func accept(connection: NSXPCConnection) -> Bool {
        let service = AnalysisService()
        connection.exportedObject = service
        connection.exportedInterface = NSXPCInterface(with: MSEAnalysisXPCProtocol.self)
        connection.invalidationHandler = {
            NSLog("MobileStockfishExtension host connection invalidated in process %d",
                  ProcessInfo.processInfo.processIdentifier)
            service.invalidate()
        }
        connection.interruptionHandler = {
            NSLog("MobileStockfishExtension host connection interrupted in process %d",
                  ProcessInfo.processInfo.processIdentifier)
        }
        connection.resume()
        return true
    }
}
