import SwiftUI
import JachtseizoenUI

@main
struct JachtseizoenMacPreviewApp: App {
    var body: some Scene {
        WindowGroup("Jachtseizoen — iPhone Preview") {
            RootView()
                .frame(minWidth: 390, idealWidth: 402, maxWidth: 460, minHeight: 780, idealHeight: 874)
                .preferredColorScheme(.dark)
        }
        .windowResizability(.contentSize)
    }
}
