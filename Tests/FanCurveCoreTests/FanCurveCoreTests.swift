import XCTest
import FanCurveCore

final class FanCurveCoreTests: XCTestCase {
    private func makeConfig() -> FanCurveConfig {
        FanCurveConfig(
            groups: [
                SensorGroup(name: "cpu", keys: ["Tp01", "Tp0H"], mode: .average),
                SensorGroup(name: "gpu", keys: ["Tg05", "Tg0S"], mode: .average),
            ],
            curve: [
                CurvePoint(tempC: 40, rpm: 1000),
                CurvePoint(tempC: 60, rpm: 1200),
                CurvePoint(tempC: 75, rpm: 2000),
                CurvePoint(tempC: 85, rpm: 3200),
                CurvePoint(tempC: 95, rpm: 4500),
                CurvePoint(tempC: 100, rpm: 4900),
            ],
            hysteresisCelsius: 2.5,
            rpmDeadband: 50,
            emaAlpha: 0.35,
            fastAttackDeltaCelsius: 3.0,
            maxRampUpRPMps: 400,
            maxRampDownRPMps: 150,
            minDwellSeconds: 3.0,
            emergencyTempCelsius: 100.0,
            staleTimeoutSeconds: 10.0
        )
    }

    func testCurveInterpolationAndClamping() {
        let curve = FanCurve(points: [
            CurvePoint(tempC: 40, rpm: 1000),
            CurvePoint(tempC: 60, rpm: 1200),
            CurvePoint(tempC: 80, rpm: 3000),
        ])
        XCTAssertEqual(curve.rpm(for: 20), 1000, accuracy: 0.001)
        XCTAssertEqual(curve.rpm(for: 50), 1100, accuracy: 0.001)
        XCTAssertEqual(curve.rpm(for: 70), 2100, accuracy: 0.001)
        XCTAssertEqual(curve.rpm(for: 90), 3000, accuracy: 0.001)
    }

    func testControllerRampsUpAndHonorsDwell() {
        let controller = FanCurveController(config: makeConfig())
        let readings: [String: Double] = ["Tp01": 70, "Tp0H": 70, "Tg05": 60, "Tg0S": 60]
        let first = controller.update(readings: readings, fanMin: 1000, fanMax: 4900,
                                      actualRPM: 1000, now: 100)
        XCTAssertNotNil(first.targetRPM)
        XCTAssertEqual(first.action, .curveUp)
        XCTAssertEqual(first.targetRPM!, 1733.33, accuracy: 1)

        let second = controller.update(readings: readings, fanMin: 1000, fanMax: 4900,
                                       actualRPM: 1800, now: 102)
        XCTAssertEqual(second.targetRPM!, 1733.33, accuracy: 1)
        XCTAssertEqual(second.action, .hold)
    }

    func testControllerDropsAfterDwellAndRateLimit() {
        let controller = FanCurveController(config: makeConfig())
        let readings: [String: Double] = ["Tp01": 70, "Tp0H": 70, "Tg05": 60, "Tg0S": 60]
        _ = controller.update(readings: readings, fanMin: 1000, fanMax: 4900,
                              actualRPM: 1000, now: 100)
        let second = controller.update(readings: readings, fanMin: 1000, fanMax: 4900,
                                       actualRPM: 1800, now: 102)
        XCTAssertEqual(second.action, .hold)
        XCTAssertEqual(second.targetRPM!, 1733.33, accuracy: 1)
        let third = controller.update(readings: readings, fanMin: 1000, fanMax: 4900,
                                      actualRPM: 1800, now: 104)
        XCTAssertEqual(third.action, .curveDown)
        XCTAssertEqual(third.targetRPM!, 1600.0, accuracy: 1)
    }

    func testRateLimitActuallyBinds() {
        var config = makeConfig()
        config.maxRampDownRPMps = 5
        let controller = FanCurveController(config: config)
        let readings: [String: Double] = ["Tp01": 70, "Tp0H": 70, "Tg05": 60, "Tg0S": 60]
        _ = controller.update(readings: readings, fanMin: 1000, fanMax: 4900,
                              actualRPM: 1000, now: 100)
        let decision = controller.update(readings: readings, fanMin: 1000, fanMax: 4900,
                                         actualRPM: 1733, now: 104)
        XCTAssertEqual(decision.action, .curveDown)
        XCTAssertEqual(decision.targetRPM!, 1713.33, accuracy: 1)
    }

    func testEmergencyOverridesEverything() {
        let controller = FanCurveController(config: makeConfig())
        let readings: [String: Double] = ["Tp01": 105, "Tp0H": 105, "Tg05": 90, "Tg0S": 90]
        let decision = controller.update(readings: readings, fanMin: 1000, fanMax: 4900,
                                         actualRPM: 1000, now: 100)
        XCTAssertEqual(decision.action, .emergency)
        XCTAssertEqual(decision.targetRPM!, 4900, accuracy: 0.1)
    }

    func testStaleSensorsFallbackToAuto() {
        let controller = FanCurveController(config: makeConfig())
        _ = controller.update(readings: ["Tp01": 60, "Tp0H": 60], fanMin: 1000,
                              fanMax: 4900, actualRPM: 1000, now: 100)
        let decision = controller.update(readings: [:], fanMin: 1000, fanMax: 4900,
                                         actualRPM: 1000, now: 120)
        XCTAssertEqual(decision.action, .fallbackAuto)
        XCTAssertNil(decision.targetRPM)
    }

    func testDisplayOnlySensorKeysDoNotAffectControl() {
        let controller = FanCurveController(config: makeConfig())
        let readings: [String: Double] = [
            "Tp01": 50, "Tp0H": 50,
            "Tg05": 40, "Tg0S": 40,
            "Ta0p": 120, "TPMP": 120,
        ]
        let decision = controller.update(readings: readings, fanMin: 1000, fanMax: 4900,
                                         actualRPM: 1000, now: 100)
        XCTAssertEqual(decision.groupTempsC["cpu"], 50)
        XCTAssertEqual(decision.groupTempsC["gpu"], 40)
        XCTAssertEqual(decision.maxSensorTempC ?? -1, 50)
        XCTAssertNotEqual(decision.action, .emergency)
    }

    func testStoppedCoreSentinelsDoNotDragDownCpuAverage() {
        var config = makeConfig()
        config.groups = [SensorGroup(
            name: "cpu",
            keys: ["Tp01", "Tp0H", "Tp0P", "Tp0X", "Tp1j", "Tp1z"],
            mode: .average
        )]
        let controller = FanCurveController(config: config)
        let readings: [String: Double] = [
            "Tp01": 2.3, "Tp0H": 2.3, "Tp0P": 2.3, "Tp0X": 2.3,
            "Tp1j": 60, "Tp1z": 60,
        ]
        let decision = controller.update(readings: readings, fanMin: 1000, fanMax: 4900,
                                         actualRPM: 1000, now: 100)
        XCTAssertEqual(decision.groupTempsC["cpu"] ?? -1, 60, accuracy: 0.001)
    }

    func testValidationRejectsBadCurve() {
        var config = makeConfig()
        config.curve = [CurvePoint(tempC: 80, rpm: 3000), CurvePoint(tempC: 70, rpm: 2000)]
        XCTAssertThrowsError(try config.validated())
    }

    func testValidationRejectsNonFiniteValues() {
        var config = makeConfig()
        config.emaAlpha = .nan
        XCTAssertThrowsError(try config.validated())
        config = makeConfig()
        config.emergencyTempCelsius = .nan
        XCTAssertThrowsError(try config.validated())
        config = makeConfig()
        config.curve[1] = CurvePoint(tempC: .nan, rpm: 2000)
        XCTAssertThrowsError(try config.validated())
    }
}
