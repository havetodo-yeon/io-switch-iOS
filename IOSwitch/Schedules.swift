import Foundation

/// Slot numbers are stable on the device, even when intervening slots are empty.
struct Schedule: Identifiable, Equatable {
    static let slots = 0..<10
    static let weekdays = ["월", "화", "수", "목", "금", "토", "일"]
    static let everyDay = Set(0...6)
    static let workdays = Set(0...4)
    static let weekend: Set<Int> = [5, 6]

    let id: Int
    var channel: Channel = .first
    var power: Power = .on
    var hour = 7
    var minute = 0
    var days = everyDay
    var enabled = true

    var timeLabel: String { String(format: "%02d:%02d", hour, minute) }
    var dayLabel: String {
        if days == Self.everyDay { return "매일" }
        if days == Self.workdays { return "평일" }
        if days == Self.weekend { return "주말" }
        if days.isEmpty { return "요일 없음" }
        return days.sorted().map { Self.weekdays[$0] }.joined(separator: " · ")
    }

    func validationError(in items: [Schedule]) -> String? {
        guard Self.slots.contains(id), (0..<24).contains(hour), (0..<60).contains(minute) else {
            return "예약 시간이나 번호가 올바르지 않아요."
        }
        guard !days.isEmpty, days.isSubset(of: Self.everyDay) else {
            return "반복할 요일을 하나 이상 선택해 주세요."
        }
        if enabled && items.contains(where: {
            $0.id != id && $0.enabled && $0.channel == channel &&
            $0.hour == hour && $0.minute == minute && !$0.days.isDisjoint(with: days)
        }) {
            return "이 스위치에 같은 요일과 시각의 예약이 있어요. 시간이나 요일을 바꿔 주세요."
        }
        return nil
    }

    static func read(_ data: Data, device: Configuration) throws -> [Schedule] {
        guard data.count == slots.count * 5 else { throw ScheduleError.invalidData }
        let bytes = Array(data)
        return try slots.compactMap { id in
            let i = id * 5
            if bytes[i..<(i + 5)].allSatisfy({ $0 == 0xFF }) { return nil }
            let mask = bytes[i], hour = Int(bytes[i + 1]), minute = Int(bytes[i + 2])
            guard hour < 24, minute < 60, bytes[i + 3] <= 1, bytes[i + 4] <= 1 else {
                throw ScheduleError.invalidData
            }
            let channel = device.mappedChannel(bytes[i + 3] == 0 ? .first : .second)
            let power = device.mappedPower(bytes[i + 4] == 0 ? .on : .off, for: channel)
            let days = everyDay.filter { mask & (0x80 >> $0) != 0 }
            return Schedule(id: id, channel: channel, power: power, hour: hour,
                            minute: minute, days: days, enabled: mask & 1 != 0)
        }
    }
}

struct DeviceTime: Equatable {
    let day: Int
    let hour: Int
    let minute: Int
    let second: Int

    init(_ date: Date = Date(), timeZone: TimeZone = .current) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        day = (calendar.component(.weekday, from: date) + 5) % 7
        hour = calendar.component(.hour, from: date)
        minute = calendar.component(.minute, from: date)
        second = calendar.component(.second, from: date)
    }

    var clock: Data { Data([UInt8(day), UInt8(hour), UInt8(minute)]) }
    var revision: [UInt8] { [UInt8(hour), UInt8(minute), UInt8(second)] }

    static func label(_ data: Data) -> String? {
        let bytes = Array(data)
        guard bytes.count == 3, bytes[0] < 7, bytes[1] < 24, bytes[2] < 60 else { return nil }
        return Schedule.weekdays[Int(bytes[0])] + String(format: " %02d:%02d", Int(bytes[1]), Int(bytes[2]))
    }
}

enum ScheduleError: LocalizedError, Equatable {
    case invalidData, stale, clockMismatch, changeMismatch, invalid(String)

    var errorDescription: String? {
        switch self {
        case .invalidData: "본체의 예약 형식을 읽을 수 없어요. 예약을 변경하지 않았습니다."
        case .stale: "본체의 예약이 달라졌어요. 목록을 새로 읽고 다시 시도해 주세요."
        case .clockMismatch: "본체 시계를 맞추지 못했어요. 예약을 변경하지 않았습니다."
        case .changeMismatch: "본체에서 예약 변경을 확인하지 못했어요. 다시 조회해 주세요."
        case .invalid(let message): message
        }
    }
}

enum ScheduleChange: Equatable {
    case put(Schedule)
    case remove(Int)

    func applying(to items: [Schedule]) throws -> [Schedule] {
        switch self {
        case .put(let entry):
            if let reason = entry.validationError(in: items) { throw ScheduleError.invalid(reason) }
            return (items.filter { $0.id != entry.id } + [entry]).sorted { $0.id < $1.id }
        case .remove(let id):
            guard Schedule.slots.contains(id), items.contains(where: { $0.id == id }) else {
                throw ScheduleError.stale
            }
            return items.filter { $0.id != id }
        }
    }

    /// The timer protocol uses separate physical channel and direction fields.
    /// The optional 05 motor command for manual control never belongs in a timer.
    func packet(for device: Configuration, existing: [Schedule], now: DeviceTime) throws -> Data {
        let result = try applying(to: existing)
        switch self {
        case .put(let entry):
            var flags: UInt8 = entry.enabled ? 1 : 0
            for day in entry.days { flags |= 0x80 >> day }
            let target: UInt8 = device.mappedChannel(entry.channel) == .first ? 0 : 1
            let action: UInt8 = device.mappedPower(entry.power, for: entry.channel) == .on ? 0 : 1
            return Data([0, UInt8(entry.id), flags, UInt8(entry.hour), UInt8(entry.minute),
                         target, action] + now.revision)
        case .remove(let id):
            let revision: [UInt8] = result.isEmpty ? [255, 255, 255] : now.revision
            return Data([1, UInt8(id), 0, 0, 0, 0, 0] + revision)
        }
    }
}

enum ScheduleOperation: Equatable {
    case load
    case syncClock
    case change(ScheduleChange, original: [Schedule])

    var needsClock: Bool {
        switch self {
        case .syncClock: true
        case .change(.put(let entry), _): entry.enabled
        default: false
        }
    }
}

struct ScheduleSnapshot: Equatable {
    var items: [Schedule]
    var clock: Data
    var freeSlot: Int? {
        Schedule.slots.first { id in !items.contains { $0.id == id } }
    }
}

/// The peripheral is the source of truth. Compare before writing and verify the
/// complete table afterwards, including unrelated and disabled reservations.
struct ScheduleTransfer {
    enum Step: Equatable {
        case readTable, writeClock(Data), readClock, writeTimer(Data), verifyTable
        case finished(ScheduleSnapshot)
    }

    let operation: ScheduleOperation
    let device: Configuration
    private(set) var step: Step = .readTable
    private var snapshot = ScheduleSnapshot(items: [], clock: Data())
    private var requestedClock: Data?

    init(operation: ScheduleOperation, device: Configuration) {
        self.operation = operation
        self.device = device
    }

    mutating func advance(value: Data = Data(), now: DeviceTime = DeviceTime()) throws {
        switch step {
        case .readTable:
            snapshot.items = try Schedule.read(value, device: device)
            if case let .change(change, original) = operation {
                guard original == snapshot.items else { throw ScheduleError.stale }
                _ = try change.applying(to: original)
            }
            if operation.needsClock {
                requestedClock = now.clock
                step = .writeClock(now.clock)
            } else {
                step = .readClock
            }
        case .writeClock:
            step = .readClock
        case .readClock:
            if let requestedClock, value != requestedClock && value != now.clock {
                throw ScheduleError.clockMismatch
            }
            snapshot.clock = value
            if case let .change(change, original) = operation {
                step = .writeTimer(try change.packet(for: device, existing: original, now: now))
            } else {
                step = .finished(snapshot)
            }
        case .writeTimer:
            step = .verifyTable
        case .verifyTable:
            guard case let .change(change, original) = operation,
                  let items = try? Schedule.read(value, device: device),
                  items == (try change.applying(to: original)) else {
                throw ScheduleError.changeMismatch
            }
            snapshot.items = items
            step = .finished(snapshot)
        case .finished:
            break
        }
    }
}
