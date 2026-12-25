import Dog
import UIKit

extension UIApplication {
    static func gracefullyTerminate() {
        Dog.shared.join("Terminator", "calling gracefully terminate", level: .warning)
        CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication)
    }

    static func prepareForExitAndSuspend() {
        UIApplication.gracefullyTerminate()
        UIApplication.shared.perform(#selector(NSXPCConnection.suspend))
    }
}
