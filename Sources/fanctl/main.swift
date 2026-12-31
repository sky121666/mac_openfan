import Foundation
import SMC
import FanCurveCore

private let smc = SMC()

struct Options {
    var configPath = "/usr/local/etc/mac_openfan.json"
    var socketPath = "/var/run/mac_openfan.sock"
    var command = "status"
    var rpm: Double?
}

func usage() {
    print("""
    fanctl - control the fancurved temperature-curve daemon

    Usage:
      fanctl [--config|-c PATH] [--socket|-s PATH] status
      fanctl [--config|-c PATH] [--socket|-s PATH] reload
      fanctl [--config|-c PATH] [--socket|-s PATH] auto
      fanctl [--config|-c PATH] [--socket|-s PATH] fixed <rpm>
      fanctl [--config|-c PATH] [--socket|-s PATH] sensors
      fanctl [--help|-h]
    """)
}

func parse() -> Options {
    var options = Options()
    var args = Array(CommandLine.arguments.dropFirst())
    var positional: [String] = []
    while !args.isEmpty {
        let arg = args.removeFirst()
        switch arg {
        case "--config", "-c":
            guard !args.isEmpty else { FileHandle.standardError.write(Data("--config requires a path\n".utf8)); exit(2) }
            options.configPath = args.removeFirst()
        case "--socket", "-s":
            guard !args.isEmpty else { FileHandle.standardError.write(Data("--socket requires a path\n".utf8)); exit(2) }
            options.socketPath = args.removeFirst()
        case "--help", "-h":
            usage(); exit(0)
        default:
            if arg.hasPrefix("-") {
                FileHandle.standardError.write(Data("unknown option: \(arg)\n".utf8))
                usage()
                exit(2)
            }
            positional.append(arg)
        }
    }
    if let first = positional.first { options.command = first }
    if options.command == "fixed" {
        guard positional.count == 2, let rpm = Double(positional[1]), rpm.isFinite else {
            FileHandle.standardError.write(Data("fixed requires a finite RPM value\n".utf8))
            exit(2)
        }
        options.rpm = rpm
    }
    return options
}

func printJSON(_ object: Any) {
    guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]),
          let string = String(data: data, encoding: .utf8) else {
        FileHandle.standardError.write(Data("cannot encode JSON response\n".utf8))
        exit(1)
    }
    print(string)
}

func send(_ request: [String: Any], options: Options) throws -> Data {
    let data = try JSONSerialization.data(withJSONObject: request, options: [])
    return try UnixSocketClient.request(path: options.socketPath, requestData: data)
}

func readSensorTemps(_ config: FanCurveConfig) -> [String: Double] {
    var temps: [String: Double] = [:]
    for group in config.groups {
        for key in group.keys {
            if let value = try? smc.temperature(key), value.isFinite, value > -20, value < 150 {
                temps[key] = value
            }
        }
    }
    return temps
}

func directStatus(options: Options) -> [String: Any] {
    do {
        try smc.open()
        defer { smc.close() }
        var result: [String: Any] = ["ok": true, "daemon": false]
        let config = try FanCurveConfig.load(from: URL(fileURLWithPath: options.configPath))
        let info = try smc.fanInfo(config.fanIndex)
        result["fan"] = [
            "actual_rpm": info.actualRPM, "min_rpm": info.minRPM,
            "max_rpm": info.maxRPM, "mode": Int(info.mode),
        ]
        result["sensors_c"] = readSensorTemps(config).mapValues { round($0 * 100) / 100 }
        return result
    } catch {
        return ["ok": false, "error": "\(error)"]
    }
}

let options = parse()

if options.command == "sensors" {
    do {
        try smc.open()
        let config = try FanCurveConfig.load(from: URL(fileURLWithPath: options.configPath))
        let temps = readSensorTemps(config)
        smc.close()
        printJSON(temps)
        exit(0)
    } catch {
        smc.close()
        FileHandle.standardError.write(Data("\(error)\n".utf8))
        exit(1)
    }
}

if options.command == "status" {
    if let response = try? send(["command": "status"], options: options),
       let object = try? JSONSerialization.jsonObject(with: response) as? [String: Any] {
        printJSON(object)
        exit(0)
    }
    let status = directStatus(options: options)
    printJSON(status)
    exit(status["ok"] as? Bool == true ? 0 : 1)
}

var request: [String: Any] = ["command": options.command]
if let rpm = options.rpm { request["rpm"] = rpm }

do {
    let response = try send(request, options: options)
    guard let object = try? JSONSerialization.jsonObject(with: response),
          let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]),
          let string = String(data: data, encoding: .utf8) else {
        FileHandle.standardError.write(Data("invalid daemon response\n".utf8))
        exit(1)
    }
    print(string)
} catch let error as SocketError {
    // 仅在 daemon 确实不可连接时直写 SMC 恢复自动；超时说明 daemon 仍在运行，避免争用。
    if case .connectFailed = error, options.command == "auto" {
        do {
            try smc.open()
            let config = try FanCurveConfig.load(from: URL(fileURLWithPath: options.configPath))
            try smc.setMode(config.fanIndex, 0)
            smc.close()
            printJSON(["ok": true, "mode": "auto", "daemon": false])
            exit(0)
        } catch {
            smc.close()
            FileHandle.standardError.write(Data("restore auto failed: \(error)\n".utf8))
            exit(1)
        }
    }
    FileHandle.standardError.write(Data("fancurved is not reachable at \(options.socketPath): \(error)\n".utf8))
    exit(1)
} catch {
    FileHandle.standardError.write(Data("fancurved request failed: \(error)\n".utf8))
    exit(1)
}
