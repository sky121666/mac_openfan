import Foundation
import SMC
import FanCurveCore

private let smc = SMC()
private let motherboardKeys = ["Ta0p", "TPMP"]

struct Options {
    var configPath = "/usr/local/etc/mac_openfan.json"
    var socketPath = "/var/run/mac_openfan.sock"
    var dryRun = false
}

func usage() {
    print("fancurved [--config PATH] [--socket PATH] [--dry-run]")
}

func parseOptions() -> Options {
    var options = Options(), args = Array(CommandLine.arguments.dropFirst())
    while !args.isEmpty {
        let arg = args.removeFirst()
        switch arg {
        case "--config", "-c":
            guard !args.isEmpty else { FileHandle.standardError.write(Data("--config requires a path\n".utf8)); usage(); exit(2) }
            options.configPath = args.removeFirst()
        case "--socket", "-s":
            guard !args.isEmpty else { FileHandle.standardError.write(Data("--socket requires a path\n".utf8)); usage(); exit(2) }
            options.socketPath = args.removeFirst()
        case "--dry-run": options.dryRun = true
        case "--help", "-h": usage(); exit(0)
        default: FileHandle.standardError.write(Data("unknown argument: \(arg)\n".utf8)); usage(); exit(2)
        }
    }
    return options
}

func json(_ object: Any) -> Data {
    (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]))
        ?? Data(#"{"ok":false,"error":"response encoding failed"}"#.utf8)
}

private func errorResponse(_ message: String) -> Data {
    json(["ok": false, "error": message])
}

enum RunMode {
    case auto
    case fixed(Double)
}

final class SharedState: @unchecked Sendable {
    let lock = NSLock()
    let controlLock = NSLock()
    let configPath: String
    var config: FanCurveConfig
    var controller: FanCurveController
    var mode: RunMode = .auto
    var decision: ControlDecision?
    var fan: FanInfo?
    var displayTemps: [String: Double] = [:]
    var lastError: String?
    var failures = 0
    let startedAt = Date()
    var stopped = false

    init(configPath: String, config: FanCurveConfig) {
        self.configPath = configPath; self.config = config
        controller = FanCurveController(config: config)
    }

    func withLock<T>(_ body: () -> T) -> T {
        lock.lock(); defer { lock.unlock() }
        return body()
    }

    func controlSync<T>(_ body: () -> T) -> T {
        controlLock.lock(); defer { controlLock.unlock() }
        return body()
    }

    func resetFailuresLocked() { failures = 0 }

    func noteFailure(index: Int) {
        let shouldRestore = withLock {
            failures += 1
            let restore = failures >= 3
            if restore { failures = 0 }
            return restore
        }
        if shouldRestore {
            restoreAuto(index)
            withLock { mode = .auto; lastError = nil }
        }
    }

    func snapshot() -> [String: Any] {
        withLock {
            var result: [String: Any] = [
                "ok": true, "pid": ProcessInfo.processInfo.processIdentifier,
                "uptime_seconds": Int(Date().timeIntervalSince(startedAt)),
                "config_path": configPath,
                "mode": { if case .fixed = mode { return "fixed" } else { return "auto" } }(),
            ]
            if case .fixed(let rpm) = mode { result["fixed_rpm"] = rpm }
            if let fan {
                result["fan"] = ["actual_rpm": round(fan.actualRPM * 10) / 10,
                                 "min_rpm": fan.minRPM, "max_rpm": fan.maxRPM, "mode": Int(fan.mode)]
            }
            if let decision {
                var control: [String: Any] = [
                    "action": decision.action.rawValue, "reason": decision.reason,
                    "group_temps_c": decision.groupTempsC.mapValues { round($0 * 100) / 100 },
                ]
                if let value = decision.targetRPM { control["target_rpm"] = round(value) }
                if let value = decision.controlTempC { control["control_temp_c"] = round(value * 100) / 100 }
                if let value = decision.smoothedTempC { control["smoothed_temp_c"] = round(value * 100) / 100 }
                if let value = decision.maxSensorTempC { control["max_sensor_temp_c"] = round(value * 100) / 100 }
                result["control"] = control
            }
            if !displayTemps.isEmpty { result["display_temps_c"] = displayTemps.mapValues { round($0 * 100) / 100 } }
            if let lastError { result["last_error"] = lastError }
            return result
        }
    }
}

func readTemperatures(_ keys: [String]) -> [String: Double] {
    var result: [String: Double] = [:]
    for key in Set(keys) {
        if let value = try? smc.temperature(key), value.isFinite, value > -20, value < 150 {
            result[key] = value
        }
    }
    return result
}

func sample(_ groups: [SensorGroup]) -> (readings: [String: Double], temps: [String: Double]) {
    let readings = readTemperatures(groups.flatMap(\.keys) + motherboardKeys)
    var temps: [String: Double] = [:]
    for group in groups {
        var values = group.keys.compactMap { readings[$0] }
        if values.count >= 3 {
            let sorted = values.sorted(), median = sorted[sorted.count / 2]
            values = values.filter { $0 >= median - 25 && $0 <= median + 40 }
        }
        guard !values.isEmpty else { continue }
        temps[group.name] = group.mode == .max ? values.max()! : values.reduce(0, +) / Double(values.count)
    }
    for key in motherboardKeys {
        if let value = readings[key] {
            temps["motherboard"] = value; break
        }
    }
    return (readings, temps)
}

func applyTarget(_ index: Int, _ rpm: Double, _ fan: FanInfo) throws {
    if fan.mode != 1 { try smc.setMode(index, 1); Thread.sleep(forTimeInterval: 0.08) }
    // 稳态先比对目标寄存器，避免每轮无条件睡眠阻塞 status；外部改写仍会被检测并重写。
    if let current = try? smc.temperature("F\(index)Tg"), abs(current - rpm) <= 1 { return }
    try smc.setTarget(index, rpm)
    var last: Double?
    var readError: Error?
    for _ in 0..<6 {
        Thread.sleep(forTimeInterval: 0.05)
        do {
            let current = try smc.temperature("F\(index)Tg")
            last = current
            if abs(current - rpm) <= 1 { return }
        } catch { readError = error }
    }
    if let last {
        throw SMCError("目标转速回读不一致：请求 \(rpm)，回读 \(last)")
    }
    throw SMCError("目标转速回读失败：请求 \(rpm)，\(readError.map { String(describing: $0) } ?? "未知错误")")
}

func restoreAuto(_ index: Int) {
    try? smc.setMode(index, 0)
}

func handle(_ data: Data, _ shared: SharedState) -> Data {
    guard let request = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let command = request["command"] as? String else {
        return errorResponse("invalid JSON request")
    }
    switch command {
    case "status": return json(shared.snapshot())
    case "reload":
        do {
            let config = try FanCurveConfig.load(from: URL(fileURLWithPath: shared.configPath))
            shared.withLock {
                shared.config = config
                shared.controller = FanCurveController(config: config)
                shared.lastError = nil
                shared.resetFailuresLocked()
            }
            return json(["ok": true, "reloaded": true])
        } catch {
            shared.withLock { shared.lastError = "\(error)" }
            return errorResponse("\(error)")
        }
    case "auto", "curve":
        shared.withLock { shared.mode = .auto; shared.decision = nil; shared.lastError = nil; shared.resetFailuresLocked() }
        return json(["ok": true, "mode": "auto"])
    case "fixed":
        guard let rpm = (request["rpm"] as? NSNumber)?.doubleValue else { return errorResponse("missing rpm") }
        let config = shared.withLock { shared.config }
        do {
            let fan = try smc.fanInfo(config.fanIndex)
            let low = config.minRPM ?? fan.minRPM, high = config.maxRPM ?? fan.maxRPM
            let target = min(max(rpm, min(low, high)), max(low, high))
            try applyTarget(config.fanIndex, target, fan)
            shared.withLock {
                shared.mode = .fixed(target)
                shared.decision = nil
                shared.lastError = nil
                shared.resetFailuresLocked()
            }
            return json(["ok": true, "mode": "fixed", "rpm": target])
        } catch {
            shared.withLock { shared.lastError = "\(error)" }
            return errorResponse("\(error)")
        }
    default: return errorResponse("unknown command: \(command)")
    }
}

func run(_ options: Options) -> Int32 {
    let config: FanCurveConfig
    do { config = try FanCurveConfig.load(from: URL(fileURLWithPath: options.configPath)); try smc.open() }
    catch { return 1 }
    defer { smc.close() }

    let shared = SharedState(configPath: options.configPath, config: config)
    let initialFan: FanInfo
    do {
        initialFan = try smc.fanInfo(config.fanIndex)
    } catch { return 1 }

    if options.dryRun {
        let sample = sample(config.groups)
        let decision = shared.controller.update(readings: sample.readings, fanMin: initialFan.minRPM,
                                                fanMax: initialFan.maxRPM, actualRPM: initialFan.actualRPM,
                                                now: ProcessInfo.processInfo.systemUptime)
        print(String(data: json(["dry_run": true, "action": decision.action.rawValue,
                                 "target_rpm": decision.targetRPM.map { $0 as Any } ?? NSNull(), "reason": decision.reason,
                                 "group_temps_c": decision.groupTempsC,
                                 "display_temps_c": sample.temps.mapValues { round($0 * 100) / 100 }]), encoding: .utf8)!)
        return 0
    }

    shared.withLock {
        shared.fan = initialFan
        shared.displayTemps = sample(config.groups).temps
    }

    let server = UnixSocketServer(path: options.socketPath)
    do { try server.start { data in shared.controlSync { handle(data, shared) } } }
    catch { return 1 }
    defer { server.stop() }

    signal(SIGPIPE, SIG_IGN)
    signal(SIGTERM, SIG_IGN); signal(SIGINT, SIG_IGN)
    var signals: [DispatchSourceSignal] = []
    for sig in [SIGTERM, SIGINT] {
        let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
        source.setEventHandler { shared.withLock { shared.stopped = true } }; source.resume(); signals.append(source)
    }

    while !shared.withLock({ shared.stopped }) {
        let started = Date()
        let loopIntervalSeconds = shared.controlSync {
            let state = shared.withLock { (config: shared.config, controller: shared.controller, mode: shared.mode) }
            let config = state.config, controller = state.controller, mode = state.mode
            do {
                let fan = try smc.fanInfo(config.fanIndex)
                let sample = sample(config.groups)
                shared.withLock { shared.fan = fan; shared.displayTemps = sample.temps }
                switch mode {
                case .fixed(let fixed):
                    try applyTarget(config.fanIndex, fixed, fan)
                    let controlTemp = sample.temps.values.max()
                    let decision = ControlDecision(targetRPM: fixed, controlTempC: controlTemp,
                                                   smoothedTempC: nil, maxSensorTempC: controlTemp,
                                                   groupTempsC: sample.temps, action: .hold,
                                                   reason: "fixed \(Int(fixed)) RPM")
                    shared.withLock {
                        shared.decision = decision
                        shared.lastError = nil
                        shared.resetFailuresLocked()
                    }
                case .auto:
                    let decision = controller.update(readings: sample.readings, fanMin: fan.minRPM,
                                                     fanMax: fan.maxRPM, actualRPM: fan.actualRPM,
                                                     now: ProcessInfo.processInfo.systemUptime)
                    shared.withLock { shared.decision = decision }
                    if decision.action == .fallbackAuto { _ = try? smc.setMode(config.fanIndex, 0) }
                    else if let target = decision.targetRPM {
                        try applyTarget(config.fanIndex, target, fan)
                        shared.withLock { shared.lastError = nil; shared.resetFailuresLocked() }
                    }
                }
                return config.loopIntervalSeconds
            } catch {
                shared.noteFailure(index: config.fanIndex)
                return config.loopIntervalSeconds
            }
        }
        let remaining = max(0.05, loopIntervalSeconds - Date().timeIntervalSince(started))
        RunLoop.main.run(until: Date(timeIntervalSinceNow: remaining))
    }
    restoreAuto(config.fanIndex)
    return 0
}

exit(run(parseOptions()))
