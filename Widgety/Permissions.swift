import AppKit
import Observation

enum Access: Equatable {
    case allowed, denied, notAsked

    var name: String {
        switch self {
        case .allowed: "Allowed"
        case .denied: "Off"
        case .notAsked: "Not asked yet"
        }
    }
}

enum Permission: CaseIterable, Identifiable {
    case location, audio, brave

    var id: Self { self }

    var name: String {
        switch self {
        case .location: "Location"
        case .audio: "System audio"
        case .brave: "Control Brave"
        }
    }

    var reason: String {
        switch self {
        case .location: "Shows the weather for your city. Rounded to about 10 km before it goes to the weather service."
        case .audio: "Measures the music so the progress bar can move with it. Never saved or sent."
        case .brave: "For YouTube Music's own volume, shuffle, repeat and sharp covers. Only needed if you turn that on under Player."
        }
    }

    func openSystemSettings() {
        let pane = switch self {
        case .location: "Privacy_LocationServices"
        case .audio: "Privacy_ScreenCapture"
        case .brave: "Privacy_Automation"
        }
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }
}

/// System audio permission. macOS has no public way to read it, so this uses the private TCC framework.
/// If that ever goes away, macOS still asks when the audio is first read.
enum AudioPermission {
    private typealias Preflight = @convention(c) (CFString, CFDictionary?) -> Int
    private typealias Request = @convention(c) (CFString, CFDictionary?, @escaping @convention(block) (Bool) -> Void) -> Void

    private static let library = dlopen("/System/Library/PrivateFrameworks/TCC.framework/Versions/A/TCC", RTLD_NOW)
    private static let service = "kTCCServiceAudioCapture" as CFString

    static var access: Access {
        guard let function = dlsym(library, "TCCAccessPreflight") else { return .notAsked }
        return access(unsafeBitCast(function, to: Preflight.self)(service, nil))
    }

    static func access(_ code: Int) -> Access {
        switch code {
        case 0: .allowed
        case 1: .denied
        default: .notAsked
        }
    }

    static func request(_ done: @escaping (Bool) -> Void) {
        guard let function = dlsym(library, "TCCAccessRequest") else { return done(true) }
        unsafeBitCast(function, to: Request.self)(service, nil) { granted in DispatchQueue.main.async { done(granted) } }
    }
}

enum BravePermission {
    /// Nil while Brave is closed, because macOS can't tell then.
    static var access: Access? {
        var brave = AEAddressDesc()
        let id = Array("com.brave.Browser".utf8)
        guard AECreateDesc(typeApplicationBundleID, id, id.count, &brave) == noErr else { return nil }
        defer { AEDisposeDesc(&brave) }
        switch AEDeterminePermissionToAutomateTarget(&brave, typeWildCard, typeWildCard, false) {
        case noErr: return .allowed
        case OSStatus(errAEEventNotPermitted): return .denied
        case -1744: return .notAsked // macOS would have to ask first
        default: return nil
        }
    }
}
