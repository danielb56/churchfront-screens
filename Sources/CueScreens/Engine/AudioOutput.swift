import AVFoundation
import CoreAudio
import Foundation
import Observation

/// Where CueScreens sends its sound. The music (the audio bin), slide audio and the media
/// layer's video sound all play through one output device, chosen in the Audio tab and saved in
/// the show's control settings (`audioOutputDevice`, `audioOutputName`). Empty is the Mac's
/// default output, as before. A church sending stereo to Dante picks Dante Virtual Soundcard:
/// its first two channels are left and right.
///
/// The choice is looked for by UID, then by name (a device's UID can change when its driver is
/// reinstalled). When the chosen device isn't connected, the sound plays through the Mac's
/// default output and the Audio tab says so; the moment it comes back (Dante Virtual Soundcard
/// started after CueScreens) the sound moves to it. Checked every two seconds, so a change made
/// anywhere (the picker, set_object on control, a device appearing) takes effect without a relaunch.
/// The two-second look at the Mac's devices is done off the main thread: the system can take seconds to
/// answer while devices come and go (a display with speakers going to sleep, a sound card restarting),
/// and the window must not wait on it.
@MainActor
@Observable
final class AudioOutput {
    static let shared = AudioOutput()

    struct Device: Hashable, Identifiable { var id: String { uid }; var uid: String; var name: String; var channels: Int }

    /// The devices that can play sound, refreshed with each check.
    private(set) var devices: [Device] = []
    /// What the sound is going to now: a device's UID, or nil for the Mac's default.
    private(set) var appliedUID: String?
    /// The Mac's default output's name, for the picker's first row.
    private(set) var defaultName = ""
    /// The chosen device isn't connected, so the sound is on the Mac's default instead.
    var missing: Bool { !chosenName.isEmpty && resolvedUID == nil }

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var looking = false
    private static let lookQueue = DispatchQueue(label: "audio-output-devices", qos: .utility)

    private init() {}

    var chosenUID: String { Store.shared.show.control.audioOutputDevice }
    var chosenName: String { Store.shared.show.control.audioOutputName }

    /// The chosen device's UID if it's here (by UID, else by name), else nil.
    var resolvedUID: String? {
        guard !chosenUID.isEmpty || !chosenName.isEmpty else { return nil }
        if let d = devices.first(where: { $0.uid == chosenUID }) { return d.uid }
        if !chosenName.isEmpty, let d = devices.first(where: { $0.name == chosenName }) { return d.uid }
        return nil
    }

    func start() {
        guard !started else { return }
        started = true
        check(force: true)
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
            MainActor.assumeIsolated { AudioOutput.shared.poll() }
        }
    }

    /// The timer's look: asks the system off the main thread, one question at a time, and takes the answer
    /// back on the main thread. A slow answer delays only the next look.
    private func poll() {
        guard !looking else { return }
        looking = true
        Self.lookQueue.async {
            let found = Self.gather()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    AudioOutput.shared.looking = false
                    AudioOutput.shared.take(found.devices, found.defaultName, force: false)
                }
            }
        }
    }

    /// What the system says now: the devices that can play sound, and the default output's name.
    nonisolated static func gather() -> (devices: [Device], defaultName: String) {
        (outputs(), defaultOutputName() ?? "")
    }

    /// Chooses a device (nil for the Mac's default), saves it and moves the sound now.
    func choose(_ d: Device?) {
        Store.shared.editShow { s in
            s.control.audioOutputDevice = d?.uid ?? ""
            s.control.audioOutputName = d?.name ?? ""
        }
        check(force: true)
    }

    /// Looks now, on this thread. For a choice just made, which should be heard at once.
    func check(force: Bool = false) {
        let found = Self.gather()
        take(found.devices, found.defaultName, force: force)
    }

    /// Takes in what the system said, and moves the sound if the device it should be on has changed.
    func take(_ list: [Device], _ name: String, force: Bool) {
        if list != devices { devices = list }
        if name != defaultName { defaultName = name }
        let want = resolvedUID
        guard force || want != appliedUID else { return }
        let was = appliedUID
        appliedUID = want
        apply(want)
        if force && was == want { return }
        let label = want.flatMap { u in devices.first { $0.uid == u }?.name } ?? "the Mac's default output (\(defaultName))"
        Live.shared.log("Sound: \(label)" + (missing ? " (\(chosenName) isn't connected)" : ""))
    }

    private func apply(_ uid: String?) {
        AudioDeck.shared.setOutput(deviceID: uid.flatMap { AudioInputs.deviceID(uid: $0) })
        for s in MediaDeck.shared.slots { s.player.audioOutputDeviceUniqueID = uid }
        Live.shared.audioPlayer.audioOutputDeviceUniqueID = uid
    }

    // MARK: Devices on this Mac

    nonisolated static func outputs() -> [Device] {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            let ch = outputChannels(id)
            guard ch > 0, let uid = AudioInputs.string(id, kAudioDevicePropertyDeviceUID) else { return nil }
            return Device(uid: uid, name: AudioInputs.string(id, kAudioObjectPropertyName) ?? uid, channels: ch)
        }
    }

    nonisolated static func defaultOutputID() -> AudioDeviceID? {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id) == noErr, id != 0 else { return nil }
        return id
    }

    nonisolated static func defaultOutputName() -> String? {
        defaultOutputID().flatMap { AudioInputs.string($0, kAudioObjectPropertyName) }
    }

    nonisolated private static func outputChannels(_ id: AudioObjectID) -> Int {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreamConfiguration, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: 16)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, raw) == noErr else { return 0 }
        let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return list.reduce(0) { $0 + Int($1.mNumberChannels) }
    }
}
