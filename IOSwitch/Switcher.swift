import Foundation
import Observation

enum Channel: Int, CaseIterable, Identifiable, Codable {
    case first = 1, second

    var id: Int { rawValue }
    var other: Channel { self == .first ? .second : .first }
}

enum Power: String {
    case on = "켜기", off = "끄기"

    var opposite: Power { self == .on ? .off : .on }
}

struct Configuration: Codable, Equatable, Identifiable {
    let id: UUID
    let advertisedName: String
    var firstName = "스위치 1"
    var secondName = "스위치 2"
    var swap = false
    var invertFirst = false
    var invertSecond = false
    var alternateOn = false

    func title(_ channel: Channel) -> String {
        let name = (channel == .first ? firstName : secondName)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "스위치 \(channel.rawValue)" : name
    }

    func mappedChannel(_ channel: Channel) -> Channel {
        swap ? channel.other : channel
    }

    func mappedPower(_ power: Power, for channel: Channel) -> Power {
        let invert = channel == .first ? invertFirst : invertSecond
        return invert ? power.opposite : power
    }

    func command(_ channel: Channel, _ power: Power) -> Data {
        let byte: UInt8
        switch (mappedChannel(channel), mappedPower(power, for: channel)) {
        case (.first, .on): byte = 0x00
        case (.first, .off): byte = 0x01
        case (.second, .on): byte = alternateOn ? 0x05 : 0x02
        case (.second, .off): byte = 0x03
        }
        return Data([byte])
    }
}

struct Candidate: Identifiable, Equatable {
    let id: UUID
    let name: String
    let rssi: Int
}

enum Request: Equatable {
    case scan, verify(Candidate), power(Channel, Power), battery
    case schedules(ScheduleOperation)
}

enum Response {
    case found(Candidate), scanEnded, verified, written(acknowledged: Bool), level(Int)
    case schedules(ScheduleSnapshot)
    case failure(String)
}

@MainActor
protocol Radio {
    func start(_ request: Request, device: Configuration?, receive: @escaping (Response) -> Void)
    func cancel()
}

struct Receipt {
    let power: Power
    let acknowledged: Bool
    let time = Date()
}

@Observable @MainActor
final class Switcher {
    private static let storageKey = "switcher.configuration.v1"
    private let defaults: UserDefaults
    private let radio: Radio
    private(set) var device: Configuration?
    private(set) var candidates: [Candidate] = []
    private(set) var pending: Request?
    private(set) var last: [Channel: Receipt] = [:]
    private(set) var battery: (level: Int, time: Date)?
    private(set) var schedules: ScheduleSnapshot?
    private(set) var scheduleNotice: String?
    private var previewSchedules: [Schedule] = []
    private(set) var demo = false
    var error: String?

    init(radio: Radio, defaults: UserDefaults = .standard) {
        self.radio = radio
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.storageKey) {
            device = try? JSONDecoder().decode(Configuration.self, from: data)
        }
    }

    func scan() {
        guard device == nil, pending == nil else { return }
        candidates = []
        run(.scan)
    }

    func choose(_ candidate: Candidate) {
        guard device == nil, candidates.contains(candidate),
              pending == nil || pending == .scan else { return }
        cancel()
        run(.verify(candidate))
    }

    func send(_ channel: Channel, _ power: Power) {
        guard device != nil, pending == nil else { return }
        run(.power(channel, power))
    }

    func readBattery() {
        guard device != nil, pending == nil else { return }
        run(.battery)
    }

    func loadSchedules() {
        guard device != nil, pending == nil else { return }
        schedules = nil
        scheduleNotice = nil
        run(.schedules(.load))
    }

    func syncClock() {
        guard device != nil, pending == nil else { return }
        scheduleNotice = nil
        run(.schedules(.syncClock))
    }

    func updateSchedule(_ change: ScheduleChange) {
        guard device != nil, pending == nil, let schedules else { return }
        scheduleNotice = nil
        do {
            _ = try change.applying(to: schedules.items)
            run(.schedules(.change(change, original: schedules.items)))
        } catch {
            self.error = error.localizedDescription
        }
    }

    func save(_ config: Configuration) {
        guard device?.id == config.id, pending == nil else { return }
        if device != config {
            last = [:]
            schedules = nil
            scheduleNotice = nil
        }
        device = config
        if !demo {
            defaults.set(try? JSONEncoder().encode(config), forKey: Self.storageKey)
        }
    }

    func preview() {
        guard device == nil else { return }
        cancel()
        demo = true
        device = Configuration(id: UUID(), advertisedName: "미리보기", firstName: "천장등", secondName: "책상등")
        last = [.first: Receipt(power: .on, acknowledged: true), .second: Receipt(power: .off, acknowledged: true)]
        battery = (82, Date())
    }

    func forget() {
        cancel()
        if !demo { defaults.removeObject(forKey: Self.storageKey) }
        device = nil
        demo = false
        candidates = []
        last = [:]
        battery = nil
        schedules = nil
        previewSchedules = []
        scheduleNotice = nil
    }

    func cancel() {
        radio.cancel()
        if case .schedules = pending { schedules = nil }
        pending = nil
        error = nil
    }

    private func run(_ request: Request) {
        error = nil
        pending = request
        if demo {
            if case .power = request { finish(.written(acknowledged: true)) }
            if request == .battery { finish(.level(82)) }
            if case .schedules(let operation) = request {
                do {
                    if case .change(let change, _) = operation {
                        previewSchedules = try change.applying(to: previewSchedules)
                    }
                    finish(.schedules(ScheduleSnapshot(items: previewSchedules, clock: DeviceTime().clock)))
                } catch {
                    finish(.failure(error.localizedDescription))
                }
            }
            return
        }
        radio.start(request, device: device) { [weak self] response in
            self?.finish(response)
        }
    }

    private func finish(_ response: Response) {
        guard let request = pending else { return }
        if case let .found(candidate) = response, request == .scan {
            candidates.removeAll { $0.id == candidate.id }
            candidates.append(candidate)
            candidates.sort { $0.rssi > $1.rssi }
            return
        }
        pending = nil
        switch (request, response) {
        case (_, .failure(let message)):
            if case .schedules = request { schedules = nil }
            error = message
        case (.schedules(let operation), .schedules(let snapshot)):
            schedules = snapshot
            switch operation {
            case .load: scheduleNotice = nil
            case .syncClock: scheduleNotice = demo ? "체험용 시간을 맞췄어요." : "본체 시간을 맞췄어요."
            case .change(.put, _): scheduleNotice = demo ? "체험용 예약을 저장했어요." : "본체에 예약을 저장했어요."
            case .change(.remove, _): scheduleNotice = demo ? "체험용 예약을 삭제했어요." : "본체에서 예약을 삭제했어요."
            }
        case (.verify(let candidate), .verified):
            let config = Configuration(id: candidate.id, advertisedName: candidate.name)
            device = config
            save(config)
            candidates = []
        case (.power(let channel, let power), .written(let acknowledged)):
            last[channel] = Receipt(power: power, acknowledged: acknowledged)
        case (.battery, .level(let level)):
            battery = (level, Date())
        default:
            break
        }
    }
}
