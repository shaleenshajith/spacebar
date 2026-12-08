import AppKit
import AudioToolbox
import CoreAudio

/// The system output volume, kept in sync with the volume keys and device changes.
@MainActor
final class VolumeModel: ObservableObject {
    static let shared = VolumeModel()

    @Published private(set) var level: Float = 0
    @Published private(set) var isMuted = false
    @Published private(set) var canSetLevel = false
    @Published private(set) var deviceName = ""

    private var device = AudioObjectID(kAudioObjectUnknown)
    private var deviceListener: AudioObjectPropertyListenerBlock?
    private var valueListener: AudioObjectPropertyListenerBlock?
    private var listenedAddresses: [AudioObjectPropertyAddress] = []

    var percent: Int { isMuted ? 0 : Int((level * 100).rounded()) }

    /// Lucide's speaker: crossed out when muted, then no, one or two waves.
    var icon: Lucide {
        if isMuted { return .volumeX }
        if level == 0 { return .volume }
        return level < 0.5 ? .volume1 : .volume2
    }

    private init() {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.attachToDefaultDevice() }
        }
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, listener)
        deviceListener = listener
        attachToDefaultDevice()
    }

    func setLevel(_ newLevel: Float) {
        var value = Float32(min(max(newLevel, 0), 1))
        var address = Self.outputAddress(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &value)
        level = value
        if isMuted && value > 0 { setMuted(false) }
    }

    func nudge(by delta: Float) {
        setLevel(level + delta)
    }

    func setMuted(_ muted: Bool) {
        var address = Self.outputAddress(kAudioDevicePropertyMute)
        guard AudioObjectHasProperty(device, &address) else { return }
        var value: UInt32 = muted ? 1 : 0
        AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
        isMuted = muted
    }

    func toggleMute() {
        setMuted(!isMuted)
    }

    // MARK: - CoreAudio

    private func attachToDefaultDevice() {
        detachValueListeners()
        device = Self.defaultOutputDevice()
        deviceName = Self.name(of: device) ?? "Output"

        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.read() }
        }
        valueListener = listener
        for selector in [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyMute] {
            var address = Self.outputAddress(selector)
            if AudioObjectHasProperty(device, &address) {
                AudioObjectAddPropertyListenerBlock(device, &address, .main, listener)
                listenedAddresses.append(address)
            }
        }
        read()
    }

    private func detachValueListeners() {
        guard let valueListener else { return }
        for var address in listenedAddresses {
            AudioObjectRemovePropertyListenerBlock(device, &address, .main, valueListener)
        }
        listenedAddresses.removeAll()
        self.valueListener = nil
    }

    private func read() {
        var volumeAddress = Self.outputAddress(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        var volume: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        if AudioObjectGetPropertyData(device, &volumeAddress, 0, nil, &size, &volume) == noErr {
            level = volume
        }
        var settable: DarwinBoolean = false
        canSetLevel = AudioObjectHasProperty(device, &volumeAddress)
            && AudioObjectIsPropertySettable(device, &volumeAddress, &settable) == noErr
            && settable.boolValue

        var muteAddress = Self.outputAddress(kAudioDevicePropertyMute)
        var muted: UInt32 = 0
        size = UInt32(MemoryLayout<UInt32>.size)
        isMuted = AudioObjectGetPropertyData(device, &muteAddress, 0, nil, &size, &muted) == noErr && muted != 0
    }

    private static func outputAddress(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    private static func defaultOutputDevice() -> AudioObjectID {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        return device
    }

    private static func name(of device: AudioObjectID) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &name) == noErr else { return nil }
        return name?.takeRetainedValue() as String?
    }
}
