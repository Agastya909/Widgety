import Foundation

/// An app whose own volume, shuffle and repeat the player can control, and which knows its sharp covers. To support another app, add it to `all`.
/// Any other app, or one that doesn't answer, leaves the bar on the Mac's volume.
struct AppVolume {
    enum Answer: Equatable {
        case playing(level: Float, repeats: Repeat?, cover: URL?)
        case failed(help: String)
    }

    enum Action: Equatable {
        case level(Float)
        case shuffle
        case repeats(Repeat)
    }

    let bundleIDs: Set<String>
    /// Finds the song by title (any song if empty), does the action if one is given, and answers with the current state.
    let send: (_ title: String, _ action: Action?) async -> Answer

    static let all = [youTubeMusic]

    /// YouTube Music in Brave, as an installed app or a tab.
    static let youTubeMusic = AppVolume(
        bundleIDs: ["com.brave.Browser", "com.brave.Browser.app.cinhimbnkkaeohfgghhklpknlkffjgod"],
        send: { title, action in
            let (output, error) = await runScript(youTubeMusicScript, arguments: [title, scriptValues(for: action)])
            return answer(output: output, error: error)
        })

    static func answer(output: String, error: String) -> Answer {
        let words = output.split(whereSeparator: \.isWhitespace)
        if let percent = words.first.flatMap({ Float($0) }) {
            return .playing(level: min(max(percent / 100, 0), 1), repeats: repeatNames.first { $0.value == words.dropFirst().first.map(String.init) }?.key,
                            cover: words.dropFirst(2).first.flatMap { sharpCover(String($0)) })
        }
        if error.contains("(12)") { return .failed(help: "In Brave's menu bar, turn on View → Developer → Allow JavaScript from Apple Events. Then turn this on again.") }
        if error.contains("(-1743)") { return .failed(help: "Allow Widgety to control Brave under Privacy & Security → Automation. Then turn this on again.") }
        return .failed(help: "Play a song in YouTube Music in Brave. Then turn this on again.")
    }

    /// Google's image addresses end with a size, which can be asked for.
    private static func sharpCover(_ address: String) -> URL? {
        guard address.hasPrefix("https://") else { return nil }
        return URL(string: address.replacing(#/=w\d+-h\d+/#, with: "=w800-h800"))
    }

    private static let repeatNames: [Repeat: String] = [.off: "NONE", .all: "ALL", .one: "ONE"]

    /// The volume, whether to shuffle, and the repeat mode, as the script's function takes them.
    static func scriptValues(for action: Action?) -> String {
        switch action {
        case nil: "null,false,null"
        case let .level(level): "\(Int((level * 100).rounded())),false,null"
        case .shuffle: "null,true,null"
        case let .repeats(mode): "null,false,'\(repeatNames[mode]!)'"
        }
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
        set {wanted, values} to argv
        if application id "com.brave.Browser" is not running then return ""
        tell application id "com.brave.Browser"
            repeat with w in windows
                repeat with t in (tabs of w whose URL starts with "https://music.youtube.com/")
                    set song to execute t javascript "(navigator.mediaSession.metadata||{}).title||''"
                    if song is not "" and (wanted is "" or song is wanted) then
                        return execute t javascript "(function(v,shuffle,mode){
                            var s=document.querySelector('#volume-slider'),p=document.querySelector('video'),b=document.querySelector('ytmusic-player-bar');
                            if(!s||!p||!b)return '';
                            if(v!==null){
                                if(p.muted)b.querySelector('.volume').click();
                                s.setAttribute('value',v);
                                s.dispatchEvent(new CustomEvent('change',{bubbles:true}));
                            }
                            if(shuffle)b.querySelector('.shuffle').click();
                            var modes=['NONE','ALL','ONE'],now=b.getAttribute('repeat-mode');
                            if(mode&&modes.includes(now)){
                                for(var n=(modes.indexOf(mode)-modes.indexOf(now)+3)%3;n>0;n--)b.querySelector('.repeat').click();
                                now=mode;
                            }
                            return (p.muted?'0':s.getAttribute('aria-valuenow'))+' '+(now||'-')+' '+(((navigator.mediaSession.metadata||{}).artwork||[]).slice(-1)[0]||{src:''}).src;
                        })(" & values & ")"
                    end if
                end repeat
            end repeat
        end tell
        return ""
    end run
    """#
}
