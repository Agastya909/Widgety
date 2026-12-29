import AudioToolbox
import Observation

private func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
}

/// The volume of the app that is playing if it is in `AppVolume.all`, otherwise the Mac's output volume.
/// Nil when the current output has no volume control.
@Observable
final class Volume {
    private(set) var level: Float?
    /// The app's repeat mode. Nil unless the app is answering, so it also tells whether `press` works.
    private(set) var repeats: Repeat?

    @ObservationIgnored private let apps: [AppVolume]
    @ObservationIgnored private var app: AppVolume?
    @ObservationIgnored private var title = ""
    @ObservationIgnored private var isAppAnswering = false
    @ObservationIgnored private var isAsking = false
    @ObservationIgnored private var lastAsked = Date.distantPast
    @ObservationIgnored private var wanted: AppVolume.Action?

    init(apps: [AppVolume] = AppVolume.all) { self.apps = apps }

    func refresh(for track: Track?, usesApps: Bool) {
        let newApp = usesApps ? apps.first { $0.bundleIDs.contains(track?.app ?? "") } : nil
        let isNewSong = track?.title != title
        app = newApp
        title = track?.title ?? ""
        if newApp == nil {
            isAppAnswering = false
            if repeats != nil { repeats = nil }
        }
        if !isAppAnswering { readMac() }
        if newApp != nil, isNewSong || Date().timeIntervalSince(lastAsked) >= 5 { askApp() }
    }

    func set(_ value: Float) {
        let value = min(max(value, 0), 1)
        guard isAppAnswering else { return setMac(value) }
        level = value
        wanted = .level(value)
        askApp()
    }

    /// Shuffle or repeat in the app that is answering.
    func press(_ action: AppVolume.Action) {
        guard isAppAnswering else { return }
        if case let .repeats(mode) = action { repeats = mode }
        wanted = action
        askApp()
    }

    /// One question at a time; while dragging, only the latest value is sent next.
    private func askApp() {
        guard let app, !isAsking else { return }
        let title = title, action = wanted
        wanted = nil
        isAsking = true
        lastAsked = Date()
        Task { @MainActor in
            let answer = await app.send(title, action)
            isAsking = false
            guard self.app != nil else { return }
            if wanted != nil || title != self.title { return askApp() }
            if case let .playing(level, repeats, _) = answer {
                isAppAnswering = true
                if level != self.level { self.level = level }
                if repeats != self.repeats { self.repeats = repeats }
            } else {
                isAppAnswering = false
                repeats = nil
                readMac()
            }
        }
    }

    private var device: AudioDeviceID {
        var id = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var property = address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &property, 0, nil, &size, &id)
        return id
    }

    private var volume = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioObjectPropertyScopeOutput)

    private func readMac() {
        var value = Float(0), size = UInt32(MemoryLayout<Float>.size), settable = DarwinBoolean(false)
        let id = device
        let works = AudioObjectIsPropertySettable(id, &volume, &settable) == noErr && settable.boolValue
            && AudioObjectGetPropertyData(id, &volume, 0, nil, &size, &value) == noErr
        let new = works ? value : nil
        if new != level { level = new }
    }

    private func setMac(_ value: Float) {
        var value = value
        if AudioObjectSetPropertyData(device, &volume, 0, nil, UInt32(MemoryLayout<Float>.size), &value) == noErr { level = value }
    }
}

/// How strongly the bass, middle and treble of the Mac's sound are moving, each from 0 to 1. Audio is measured in memory and never stored.
@Observable
final class Beats {
    private(set) var levels = SIMD3<Double>.zero

    @ObservationIgnored private var tap = AudioObjectID(kAudioObjectUnknown)
    @ObservationIgnored private var device = AudioObjectID(kAudioObjectUnknown)
    @ObservationIgnored private var ioProc: AudioDeviceIOProcID?

    private let isSample: Bool

    init(isSample: Bool = false) { self.isSample = isSample }

    var isRunning: Bool { ioProc != nil }

    func levels(at date: Date) -> SIMD3<Double> { isSample ? Self.sampleLevels(at: date) : levels }

    /// A made-up beat for previews.
    static func sampleLevels(at date: Date) -> SIMD3<Double> {
        let time = date.timeIntervalSinceReferenceDate
        func pulse(_ rate: Double) -> Double { exp(-(time * rate).truncatingRemainder(dividingBy: 1) * 4) }
        return SIMD3(0.25 + 0.6 * pulse(1.9), 0.45 + 0.25 * sin(time * 1.3), 0.2 + 0.5 * pulse(3.8))
    }

    /// The first start makes macOS ask for system audio permission. If refused, the levels stay at zero.
    func start() {
        guard !isRunning else { return }
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        description.isPrivate = true
        guard AudioHardwareCreateProcessTap(description, &tap) == noErr else { return stop() }
        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Widgety",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString]],
        ]
        guard AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &device) == noErr else { return stop() }
        var meter = BeatMeter()
        AudioDeviceCreateIOProcIDWithBlock(&ioProc, device, DispatchQueue(label: "beats")) { [weak self] _, input, _, _, _ in
            let buffer = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))[0]
            guard let data = buffer.mData else { return }
            let samples = UnsafeBufferPointer(start: data.assumingMemoryBound(to: Float.self), count: Int(buffer.mDataByteSize) / 4)
            if let levels = meter.add(samples, channels: Int(buffer.mNumberChannels)) {
                DispatchQueue.main.async { if self?.isRunning == true { self?.levels = levels } }
            }
        }
        guard let ioProc, AudioDeviceStart(device, ioProc) == noErr else { return stop() }
    }

    func stop() {
        if let ioProc {
            AudioDeviceStop(device, ioProc)
            AudioDeviceDestroyIOProcID(device, ioProc)
        }
        ioProc = nil
        if device != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(device) }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        device = AudioObjectID(kAudioObjectUnknown)
        tap = AudioObjectID(kAudioObjectUnknown)
        if levels != .zero { levels = .zero }
    }
}

/// Turns sound into movement of the bass, middle and treble, about 47 times a second.
/// Loudness sets the size, so soft songs move softly. Beats and sudden sounds stand out from the last second and push it up.
struct BeatMeter {
    private var low = 0.0
    private var lowAndMiddle = 0.0
    private var energy = SIMD3<Double>.zero
    private var frames = 0
    private var usual = SIMD3<Double>.zero
    private var levels = SIMD3<Double>.zero

    mutating func add(_ samples: UnsafeBufferPointer<Float>, channels: Int) -> SIMD3<Double>? {
        var result: SIMD3<Double>?
        for index in stride(from: 0, to: samples.count, by: max(channels, 1)) {
            let sample = Double(samples[index])
            low += 0.02 * (sample - low) // below roughly 150 Hz
            lowAndMiddle += 0.25 * (sample - lowAndMiddle) // below roughly 2 kHz
            let bands = SIMD3(low, lowAndMiddle - low, sample - lowAndMiddle)
            energy += bands * bands
            frames += 1
            if frames == 1024 { result = measure() }
        }
        return result
    }

    private mutating func measure() -> SIMD3<Double> {
        let quietest = SIMD3(-46.0, -52, -56) // dB where each band goes still; higher sounds carry less energy
        for band in 0..<3 {
            let now = (energy[band] / 1024).squareRoot()
            let loudness = min(max((20 * log10(max(now, 1e-9)) - quietest[band]) / 38, 0), 1)
            let punch = min(max((now / max(usual[band], 1e-6) - 1) / 0.8, 0), 1)
            usual[band] += 0.03 * (now - usual[band])
            let target = loudness * (0.3 + 0.7 * punch)
            levels[band] += (target > levels[band] ? 0.8 : 0.16) * (target - levels[band]) // quick to rise, slower to settle
        }
        energy = .zero
        frames = 0
        return levels
    }
}
