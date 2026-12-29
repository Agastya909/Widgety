import Foundation

/// An app whose own volume the player's bar can move. To support another app, add it to `all`.
/// Any other app, or one that doesn't answer, leaves the bar on the Mac's volume.
struct AppVolume {
    enum Answer: Equatable {
        case level(Float)
        case failed(help: String)
    }

    let bundleIDs: Set<String>
    /// Finds the song by title (any song if empty), sets the volume if one is given, and answers with the current volume.
    let send: (_ title: String, _ level: Float?) async -> Answer

    static let all = [youTubeMusic]

    /// YouTube Music in Brave, as an installed app or a tab.
    static let youTubeMusic = AppVolume(
        bundleIDs: ["com.brave.Browser", "com.brave.Browser.app.cinhimbnkkaeohfgghhklpknlkffjgod"],
        send: { title, level in
            let percent = level.map { String(Int(($0 * 100).rounded())) } ?? "null"
            let (output, error) = await runScript(youTubeMusicScript, arguments: [title, percent])
            return answer(output: output, error: error)
        })

    static func answer(output: String, error: String) -> Answer {
        if let percent = Float(output.trimmingCharacters(in: .whitespacesAndNewlines)) { return .level(min(max(percent / 100, 0), 1)) }
        if error.contains("(12)") { return .failed(help: "In Brave's menu bar, turn on View → Developer → Allow JavaScript from Apple Events. Then turn this on again.") }
        if error.contains("(-1743)") { return .failed(help: "Allow Widgety to control Brave under Privacy & Security → Automation. Then turn this on again.") }
        return .failed(help: "Play a song in YouTube Music in Brave. Then turn this on again.")
    }

    private static func runScript(_ script: String, arguments: [String]) async -> (output: String, error: String) {
        await withCheckedContinuation { continuation in
            let process = Process(), output = Pipe(), error = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", script, "--"] + arguments
            process.standardOutput = output
            process.standardError = error
            process.terminationHandler = { _ in
                func text(_ pipe: Pipe) -> String { String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self) }
                continuation.resume(returning: (text(output), text(error)))
            }
            do { try process.run() } catch { continuation.resume(returning: ("", "")) }
        }
    }

    /// Brave runs this apart from the page's own code, so it can only use the page's elements, not the player's functions.
    private static let youTubeMusicScript = #"""
    on run argv
        set {wanted, percent} to argv
        if application id "com.brave.Browser" is not running then return ""
        tell application id "com.brave.Browser"
            repeat with w in windows
                repeat with t in (tabs of w whose URL starts with "https://music.youtube.com/")
                    set song to execute t javascript "(navigator.mediaSession.metadata||{}).title||''"
                    if song is not "" and (wanted is "" or song is wanted) then
                        return execute t javascript "(function(v){
                            var s=document.querySelector('#volume-slider'),p=document.querySelector('video');
                            if(!s||!p)return '';
                            if(v!==null){
                                if(p.muted)document.querySelector('ytmusic-player-bar .volume').click();
                                s.setAttribute('value',v);
                                s.dispatchEvent(new CustomEvent('change',{bubbles:true}));
                            }
                            return p.muted?'0':s.getAttribute('aria-valuenow');
                        })(" & percent & ")"
                    end if
                end repeat
            end repeat
        end tell
        return ""
    end run
    """#
}
