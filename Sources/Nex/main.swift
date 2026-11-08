
import AppKit

NexSpeed.processStarted = CACurrentMediaTime()
DisplayColorProfileService.runIfRequestedAndExit()
SuperKeyMappingGuard.runIfRequestedAndExit()
Defaults.register()
MouseAccelerationGuard.runIfRequestedAndExit()

UISnapshot.runIfRequestedAndExit()
PetBench.runIfRequestedAndExit()
if CommandLine.arguments.contains("--selftest") {
    SelfTest.runAndExit()
}
if CommandLine.arguments.contains("--sensors") {
    SensorDump.runAndExit()
}
if CommandLine.arguments.contains("--uninstall") {
    Uninstaller.runAndExit()
}

SingleInstance.claim()
MenuBarItems.retireRemovedList()
MouseAccelerationService.recoverPendingAtLaunch()
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
