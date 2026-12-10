import Foundation
import Testing
@testable import QuitX

@Suite("Sensor features")
struct SensorFeatureTests {
    @Test("Raw sensor labels get readable names and groups")
    func names() {
        func describe(_ label: String, dies: Int = 0, devices: Int = 0) -> SensorCatalog.Description {
            SensorCatalog.describe(label, firstBankDies: dies, firstBankDevices: devices)
        }
        #expect(describe("PMU tdie3") == .init(kind: .processor, name: "Die 3"))
        #expect(describe("PMU2 tdie3", dies: 8) == .init(kind: .processor, name: "Die 11"))
        #expect(describe("PMU2 tdie3") == .init(kind: .processor, name: "Die 3 (2)"))
        #expect(describe("pACC MTR Temp Sensor0") == .init(kind: .processor, name: "Performance Core 1"))
        #expect(describe("eACC MTR Temp Sensor2") == .init(kind: .processor, name: "Efficiency Core 3"))
        #expect(describe("GPU MTR Temp Sensor1") == .init(kind: .graphics, name: "GPU 2"))
        #expect(describe("NAND CH0 temp") == .init(kind: .storage, name: "SSD"))
        #expect(describe("gas gauge battery") == .init(kind: .battery, name: "Battery"))
        #expect(describe("PMU2 tdev2", devices: 8) == .init(kind: .other, name: "Board 10"))
        #expect(describe("ANE MTR Temp Sensor0") == .init(kind: .other, name: "Neural Engine 1"))
        #expect(describe("Mystery") == .init(kind: .other, name: "Mystery"))
    }

    @Test("Calibration values and unconnected sensors are dropped")
    func filtering() {
        let readings = SensorMonitor.merged([
            ("PMU tcal", 51.85), ("PMU tdev1", -1.59), ("PMU tdie1", 48), ("PMU tdie8", 47),
            ("PMU2 tdie1", 45), ("PMU2 tdev2", 38), ("PMU tdev8", 36), ("gas gauge battery", 31)
        ])
        #expect(!readings.contains { $0.label.contains("tcal") || $0.celsius < 0 })
        #expect(readings.first { $0.label == "PMU2 tdie1" }?.name == "Die 9")
        #expect(readings.first { $0.label == "PMU2 tdev2" }?.name == "Board 10")
        let snapshot = SensorMonitor.Snapshot(readings: readings)
        #expect(snapshot.cpuCelsius == 140.0 / 3)
    }

    @Test("Groups follow kind order and the chosen sort")
    func grouping() {
        let snapshot = SensorMonitor.Snapshot(readings: SensorMonitor.merged([
            ("gas gauge battery", 31), ("PMU tdie10", 40), ("PMU tdie2", 60), ("NAND CH0 temp", 36)
        ]))
        let byName = snapshot.groups(sortedBy: .name)
        #expect(byName.map(\.kind) == [.processor, .storage, .battery])
        #expect(byName[0].readings.map(\.name) == ["Die 2", "Die 10"])
        let hottest = snapshot.groups(sortedBy: .hottest)
        #expect(hottest[0].readings.map(\.celsius) == [60, 40])
        #expect(StatsDetailView.sensorListHeight(groups: byName) == 4 * StatsDetailView.sensorRowHeight + 3 * StatsDetailView.sensorGroupHeaderHeight)
    }

    @Test("Fans decode from the SMC and fanless Macs say so")
    func fans() {
        #expect(SMCReader.decodeInteger(type: "ui8 ", bytes: [2]) == 2)
        #expect(SMCReader.decodeInteger(type: "ui16", bytes: [0x01, 0x02]) == 258)
        #expect(SMCReader.decodeInteger(type: "flt ", bytes: [0, 0, 0, 0]) == nil)
        let values: [String: Double] = ["F0Ac": 2_000, "F0Mn": 1_200, "F0Mx": 5_200, "F1Ac": .nan]
        let fans = SMCReader.fans(count: 2) { values[$0] }
        #expect(fans == [SMCReader.Fan(index: 0, rpm: 2_000, minimumRPM: 1_200, maximumRPM: 5_200)])
        #expect(fans.first?.fraction == 0.2)
        #expect(SMCReader.fans(count: 0) { values[$0] }.isEmpty)
        #expect(SMCReader.fans(count: nil) { values[$0] }.isEmpty)
        #expect(StatsDetailView.sensorsFootnote(fans: []) == "Read every 5 seconds. This Mac has no fans.")
        #expect(StatsDetailView.sensorsFootnote(fans: nil) == "Read every 5 seconds.")
        #expect(!StatsDetailView.sensorsFootnote(fans: fans).contains("administrator"))
    }

    @Test("Temperature unit converts and formats")
    func units() {
        typealias Unit = QuitXConfig.TemperatureUnit
        #expect(Unit.celsius.format(48.6) == "49 °C")
        #expect(Unit.fahrenheit.format(100) == "212 °F")
        #expect(Unit.fahrenheit.format(37, decimals: 1) == "98.6 °F")
        #expect(Unit.fahrenheit.compact(50) == "122°")
        #expect(Unit.celsius.compact(49.6) == "50°")
    }

    @Test("Thermal state maps to plain words")
    func thermal() {
        #expect(SensorMonitor.ThermalLevel(.nominal).title == "Normal")
        #expect(SensorMonitor.ThermalLevel(.serious).isThrottling)
        #expect(!SensorMonitor.ThermalLevel(.fair).isThrottling)
        #expect(SensorMonitor.ThermalLevel(.critical).title == "Critical")
    }

    @Test("Heat alert needs 2 sustained minutes and re-arms only after cooling")
    func heatGate() {
        var gate = HeatAlertGate()
        let t0 = Date(timeIntervalSince1970: 1_000)
        func step(_ celsius: Double?, _ seconds: TimeInterval) -> Bool {
            gate.evaluate(celsius: celsius, thresholdC: 95, now: t0.addingTimeInterval(seconds))
        }
        #expect(!step(96, 0))
        #expect(!step(97, 119))
        #expect(step(97, 120))
        #expect(!step(97, 400))
        #expect(!step(92, 410))
        #expect(!step(96, 420))
        #expect(!step(96, 600))
        #expect(!step(89, 610))
        #expect(!step(96, 620))
        #expect(!step(nil, 700))
        #expect(!step(96, 710))
        #expect(step(96, 830))
        let text = HeatAlertGate.message(celsius: 97, unit: .fahrenheit, level: .init(.serious))
        #expect(text.contains("207 °F") && text.contains("2 minutes") && text.contains("slowing"))
    }

    @Test("Sensor settings default, round-trip and clamp")
    @MainActor
    func config() throws {
        let empty = try JSONDecoder().decode(QuitXConfig.self, from: Data("{}".utf8))
        #expect(empty.temperatureUnit == .celsius)
        #expect(empty.sensorSort == .name)
        #expect(!empty.heatAlertEnabled)
        #expect(empty.heatAlertThresholdC == 95)
        var config = QuitXConfig.default
        config.temperatureUnit = .fahrenheit
        config.sensorSort = .hottest
        config.heatAlertEnabled = true
        config.heatAlertThresholdC = 80
        let decoded = try JSONDecoder().decode(QuitXConfig.self, from: JSONEncoder().encode(config))
        #expect(decoded.temperatureUnit == .fahrenheit)
        #expect(decoded.sensorSort == .hottest)
        #expect(decoded.heatAlertEnabled)
        #expect(decoded.heatAlertThresholdC == 80)
        let wild = try JSONDecoder().decode(QuitXConfig.self, from: Data(#"{"heatAlertThresholdC": 500, "temperatureUnit": "Kelvin"}"#.utf8))
        #expect(wild.heatAlertThresholdC == 105)
        #expect(wild.temperatureUnit == .celsius)
        #expect(SettingsFeature.heatAlerts.tab == .automation)
        #expect(SettingsFeature.heatAlerts.status(config: config) == "On")
    }
}
