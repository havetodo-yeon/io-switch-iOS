import CoreBluetooth
import Foundation
import Testing
@testable import IOSwitch

@Suite("2구 스위처")
@MainActor
struct SwitcherTests {
    let candidate = Candidate(id: UUID(), name: "SWITCHER_M", rssi: -51)
    private let radio = StubRadio()
    let defaults = UserDefaults(suiteName: "IOSwitchTests.\(UUID())")!

    @Test func bluetoothIdentifiersAndAdvertisement() {
        let service = CBUUID(string: "0000150b-0000-1000-8000-00805f9b34fb")
        #expect(BluetoothRadio.matches(name: "", services: [service]))
        #expect(BluetoothRadio.matches(name: "switcher_m", services: []))
        #expect(!BluetoothRadio.matches(name: "Audio", services: [CBUUID(string: "180F")]))
        #expect(BluetoothRadio.control == CBUUID(string: "000015ba-0000-1000-8000-00805f9b34fb"))
        #expect(BluetoothRadio.battery == CBUUID(string: "000015aa-0000-1000-8000-00805f9b34fb"))
    }

    @Test func batteryUsesOnlyValidFirstByte() {
        #expect(BluetoothRadio.batteryLevel(Data([0])) == 0)
        #expect(BluetoothRadio.batteryLevel(Data([100, 0])) == 100)
        #expect(BluetoothRadio.batteryLevel(Data([101])) == nil)
        #expect(BluetoothRadio.batteryLevel(Data()) == nil)
        #expect(BluetoothRadio.batteryLevel(nil) == nil)
    }

    @Test func commandTable() {
        let config = Configuration(id: candidate.id, advertisedName: candidate.name)
        #expect(config.command(.first, .on) == Data([0x00]))
        #expect(config.command(.first, .off) == Data([0x01]))
        #expect(config.command(.second, .on) == Data([0x02]))
        #expect(config.command(.second, .off) == Data([0x03]))
    }

    @Test func inversionAndSwapFollowScreenLabels() {
        var config = Configuration(id: candidate.id, advertisedName: candidate.name)
        config.invertFirst = true
        #expect(config.command(.first, .on) == Data([1]))
        #expect(config.command(.second, .on) == Data([2]))
        config.swap = true
        #expect(config.command(.first, .off) == Data([2]))
        #expect(config.command(.second, .on) == Data([0]))
        config.invertSecond = true
        #expect(config.command(.second, .on) == Data([1]))
        config.alternateOn = true
        #expect(config.command(.first, .off) == Data([5]))
        #expect(config.command(.first, .on) == Data([3]))
        #expect(config.command(.second, .off) == Data([0]))
    }

    @Test func scanAndVerifyDoNotMoveSwitches() {
        let model = Switcher(radio: radio, defaults: defaults)
        model.send(.first, .on)
        #expect(radio.requests.isEmpty)
        model.scan()
        radio.reply(.found(candidate))
        radio.reply(.found(candidate))
        #expect(model.candidates == [candidate])
        model.choose(candidate)
        #expect(model.device == nil)
        radio.reply(.failure("기기 확인 실패"))
        #expect(model.device == nil)
        #expect(model.error != nil)
        model.choose(candidate)
        radio.reply(.verified)
        #expect(model.device?.id == candidate.id)
        #expect(model.error == nil)
        #expect(radio.requests == [.scan, .verify(candidate), .verify(candidate)])
    }

    private func registered() -> Switcher {
        let model = Switcher(radio: radio, defaults: defaults)
        model.scan()
        radio.reply(.found(candidate))
        radio.reply(.scanEnded)
        model.choose(candidate)
        radio.reply(.verified)
        return model
    }

    @Test func settingsPersistButReceiptsDoNot() throws {
        let model = registered()
        var device = try #require(model.device)
        device.swap = true
        device.secondName = "책상"
        device.firstName = "   "
        #expect(device.title(.first) == "스위치 1")
        model.save(device)
        model.send(.first, .on)
        radio.reply(.written(acknowledged: true))
        let restored = Switcher(radio: radio, defaults: defaults)
        #expect(restored.device == device)
        #expect(restored.last.isEmpty)
        restored.forget()
        #expect(Switcher(radio: radio, defaults: defaults).device == nil)
    }

    @Test func serializesCommandsAndDoesNotRetryAnUncertainWrite() {
        let model = registered()
        model.send(.first, .on)
        model.send(.second, .off)
        model.readBattery()
        #expect(model.pending == .power(.first, .on))
        #expect(radio.requests.count == 3)
        radio.reply(.written(acknowledged: false))
        #expect(model.last[.first]?.acknowledged == false)
        #expect(model.last[.second] == nil)
        #expect(model.pending == nil)
        model.send(.second, .off)
        radio.reply(.failure("시간 초과"))
        #expect(model.error == "시간 초과")
        #expect(model.last[.second] == nil)
        #expect(radio.requests.count == 4)
        model.readBattery()
        radio.reply(.level(47))
        #expect(model.battery?.level == 47)
        #expect(model.last[.first]?.power == .on)
    }

    @Test func cancelPreventsLateRegistration() {
        let model = Switcher(radio: radio, defaults: defaults)
        model.scan()
        radio.reply(.found(candidate))
        model.choose(candidate)
        model.cancel()
        radio.reply(.verified)
        #expect(model.device == nil)
        #expect(model.pending == nil)
    }

    @Test func reservationsRequireAConfirmedReadAndBlockConcurrentWrites() {
        let model = registered()
        let existing = Schedule(id: 4)
        let addition = Schedule(id: 0, channel: .second, power: .off)
        let snapshot = ScheduleSnapshot(items: [existing], clock: Data([1, 9, 0]))
        model.updateSchedule(.put(addition))
        #expect(model.pending == nil)
        model.loadSchedules()
        #expect(model.pending == .schedules(.load))
        radio.reply(.schedules(snapshot))
        model.updateSchedule(.put(addition))
        model.readBattery()
        model.send(.first, .on)
        #expect(model.pending == .schedules(.change(.put(addition), original: [existing])))
        #expect(model.schedules == snapshot)
        #expect(model.scheduleNotice == nil)
        radio.reply(.failure("확인 실패"))
        #expect(model.schedules == nil)
        #expect(model.scheduleNotice == nil)
        #expect(model.error == "확인 실패")
        model.loadSchedules()
        radio.reply(.schedules(snapshot))
        model.updateSchedule(.remove(4))
        radio.reply(.schedules(ScheduleSnapshot(items: [], clock: snapshot.clock)))
        #expect(model.schedules?.items.isEmpty == true)
        #expect(model.scheduleNotice != nil)
        model.forget()
        #expect(model.schedules == nil)
    }

    @Test func previewIsIsolated() throws {
        let model = Switcher(radio: radio, defaults: defaults)
        model.preview()
        var settings = try #require(model.device)
        settings.swap = true
        model.save(settings)
        model.send(.first, .off)
        model.send(.second, .on)
        model.readBattery()
        model.loadSchedules()
        model.updateSchedule(.put(Schedule(id: 0)))
        model.syncClock()
        model.loadSchedules()
        #expect(model.schedules?.items == [Schedule(id: 0)])
        #expect(model.last[.first]?.power == .off)
        #expect(model.last[.second]?.power == .on)
        #expect(model.battery?.level == 82)
        #expect(radio.requests.isEmpty)
        #expect(Switcher(radio: radio, defaults: defaults).device == nil)
        model.forget()
        #expect(model.device == nil)
        #expect(!model.demo)
        model.preview()
        model.loadSchedules()
        #expect(model.schedules?.items == [])
        #expect(radio.requests.isEmpty)
    }
}

@MainActor
private final class StubRadio: Radio {
    var requests: [Request] = []
    private var receive: ((Response) -> Void)?
    func start(_ request: Request, device: Configuration?, receive: @escaping (Response) -> Void) {
        requests.append(request)
        self.receive = receive
    }
    func reply(_ response: Response) { receive?(response) }
    func cancel() { receive = nil }
}
