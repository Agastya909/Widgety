import AppKit

/// The panels show on one display: the chosen one, or the Mac's main display.
enum Displays {
    static func id(of screen: NSScreen) -> String {
        guard let number = screen.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID,
              let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue() else { return screen.localizedName }
        return CFUUIDCreateString(nil, uuid) as String
    }

    static var chosen: NSScreen? {
        let screens = NSScreen.screens
        return index(of: UserDefaults.standard.string(forKey: "display") ?? "", in: screens.map(id)).map { screens[$0] }
    }

    /// macOS lists the main display first, so that is the fallback when nothing is chosen or the choice is unplugged.
    static func index(of choice: String, in ids: [String]) -> Int? {
        ids.firstIndex(of: choice) ?? ids.indices.first
    }
}
