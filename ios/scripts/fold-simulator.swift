// Presses Device Hub's button that folds or unfolds the iPhone Duo simulator, since simctl has no
// command for it:
//   swift ios/scripts/fold-simulator.swift folded|unfolded
// The button is where it is on GitHub's Macs, whose screen is 1024 by 768: Device Hub doesn't tell
// scripts where its window or its buttons are. check.sh looks whether that worked.
import AppKit

NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == "com.apple.dt.Devices" }?.activate()
Thread.sleep(forTimeInterval: 2)
let button = CGPoint(x: CommandLine.arguments.last == "unfolded" ? 743 : 675, y: 679)
for type in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
    CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: button, mouseButton: .left)?.post(tap: .cghidEventTap)
    Thread.sleep(forTimeInterval: 0.2)
}
