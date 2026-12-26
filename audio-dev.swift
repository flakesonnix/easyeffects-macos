import CoreAudio
import Foundation

let system = AudioObjectID(kAudioObjectSystemObject)

func cfProp(_ id: AudioObjectID, _ sel: AudioObjectPropertySelector) -> String? {
    var addr = AudioObjectPropertyAddress(mSelector: sel, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var size = UInt32(MemoryLayout<CFString?>.size)
    var value: CFString? = nil
    if AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &value) != noErr { return nil }
    return value as String?
}

func allDevices() -> [AudioDeviceID] {
    var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    AudioObjectGetPropertyDataSize(system, &addr, 0, nil, &size)
    var devices = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
    AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &devices)
    return devices
}

func deviceIDProperty(_ sel: AudioObjectPropertySelector) -> AudioDeviceID {
    var addr = AudioObjectPropertyAddress(mSelector: sel, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    var id: AudioDeviceID = 0
    AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &id)
    return id
}

let args = CommandLine.arguments
guard args.count >= 2 else { fputs("usage: audio-dev list|get-default-output|set-default-output <UID>\n", stderr); exit(2) }

switch args[1] {
case "list":
    for d in allDevices() {
        let uid = cfProp(d, kAudioDevicePropertyDeviceUID) ?? "?"
        let name = cfProp(d, kAudioDevicePropertyDeviceNameCFString) ?? "?"
        print("\(d)\t\(uid)\t\(name)")
    }
case "get-default-output":
    let d = deviceIDProperty(kAudioHardwarePropertyDefaultOutputDevice)
    print(cfProp(d, kAudioDevicePropertyDeviceUID) ?? "?")
case "set-default-output":
    guard args.count == 3 else { exit(2) }
    let uid = args[2]
    guard let target = allDevices().first(where: { cfProp($0, kAudioDevicePropertyDeviceUID) == uid }) else {
        fputs("UID not found: \(uid)\n", stderr); exit(1)
    }
    var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var id = target
    let err = AudioObjectSetPropertyData(system, &addr, 0, nil, UInt32(MemoryLayout<AudioDeviceID>.size), &id)
    if err != noErr { fputs("set failed: \(err)\n", stderr); exit(1) }
    print("OK \(uid)")
default:
    exit(2)
}
