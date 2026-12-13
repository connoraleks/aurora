import UIKit

/// What to call this device in copy: "iPhone" or "iPad" ("this iPhone", "On this iPad").
enum DeviceName {
    /// "iPhone" or "iPad".
    static let model: String = UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
    /// Casual form: "phone" on an iPhone, "iPad" on an iPad.
    static let casual: String = UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "phone"
    /// SF Symbol for the device.
    static let symbol: String = UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
}
