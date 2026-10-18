import Foundation

// nex-battery: the only thing Nex runs as root for Battery Care. It accepts
// four fixed commands and a status read, nothing else, so the sudoers rule
// that lets Nex run it without a password cannot be stretched into
// anything wider.
//
//   nex-battery status          JSON: which keys exist and their state
//   nex-battery charge on|off   allow or inhibit charging
//   nex-battery adapter on|off  use the charger, or run on battery while plugged in
//   nex-battery led auto|green|orange|off  the MagSafe light
//
// Apple Silicon firmware moved the keys: newer machines use CHTE and CHIE,
// older ones CH0B/CH0C and CH0I. Whichever exists is used.

guard let smc = SMCClient() else {
    FileHandle.standardError.write(Data("no SMC\n".utf8))
    exit(2)
}

func write(_ name: String, _ bytes: [UInt8]) -> Bool {
    guard let key = smc.key(named: name), key.dataSize == UInt32(bytes.count) else { return false }
    return (try? smc.writeBytes(bytes, to: key)) != nil
}

func bytes(_ name: String) -> [UInt8]? {
    smc.key(named: name).flatMap(smc.readBytes)
}

func setCharging(_ allowed: Bool) -> Bool {
    if let key = smc.key(named: "CHTE"), key.dataSize > 0 {
        var value = [UInt8](repeating: 0, count: Int(key.dataSize))
        if !allowed { value[0] = 1 }
        return write("CHTE", value)
    }
    let value: UInt8 = allowed ? 0 : 2
    return write("CH0B", [value]) && write("CH0C", [value])
}

func setAdapter(_ enabled: Bool) -> Bool {
    if smc.key(named: "CHIE") != nil { return write("CHIE", [enabled ? 0 : 8]) }
    return write("CH0I", [enabled ? 0 : 1])
}

/// ACLC: 0 hands the light back to the system, 1 turns it off, 3 green,
/// 4 orange.
func setLED(_ mode: String) -> Bool {
    let value: UInt8
    switch mode {
    case "auto": value = 0
    case "off": value = 1
    case "green": value = 3
    case "orange": value = 4
    default: return false
    }
    return write("ACLC", [value])
}

func status() -> String {
    let chte = bytes("CHTE")
    let ch0b = bytes("CH0B")
    let chie = bytes("CHIE")
    let ch0i = bytes("CH0I")
    let inhibited = chte.map { $0.contains { $0 != 0 } } ?? ch0b.map { $0.first == 2 } ?? false
    let adapterOff = chie.map { $0.first == 8 } ?? ch0i.map { $0.first == 1 } ?? false
    let supported = (chte != nil || ch0b != nil)
    return #"{"supported":\#(supported),"chargingInhibited":\#(inhibited),"adapterDisabled":\#(adapterOff),"canDischarge":\#(chie != nil || ch0i != nil)}"#
}

let arguments = Array(CommandLine.arguments.dropFirst())
let ok: Bool
switch (arguments.first, arguments.dropFirst().first, arguments.count) {
case ("status", nil, 1):
    print(status())
    ok = true
case ("charge", "on", 2): ok = setCharging(true)
case ("charge", "off", 2): ok = setCharging(false)
case ("adapter", "on", 2): ok = setAdapter(true)
case ("adapter", "off", 2): ok = setAdapter(false)
case ("led", let mode?, 2) where ["auto", "off", "green", "orange"].contains(mode): ok = setLED(mode)
default:
    FileHandle.standardError.write(Data("usage: nex-battery status | charge on|off | adapter on|off | led auto|green|orange|off\n".utf8))
    exit(64)
}
exit(ok ? 0 : 1)
