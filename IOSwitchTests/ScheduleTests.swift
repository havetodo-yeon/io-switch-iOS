import CoreBluetooth
import Testing
@testable import IOSwitch

@Suite("스위처 본체 예약")
struct ScheduleTests {
    private let device = Configuration(id: UUID(), advertisedName: "SWITCHER_M")
    private let empty = Data(repeating: 0xFF, count: 50)
    // Monday 2024-01-01 14:32:07 UTC
    private let now = DeviceTime(Date(timeIntervalSince1970: 1_704_067_200 + 52_327),
                                 timeZone: TimeZone(secondsFromGMT: 0)!)
    private let entry = Schedule(id: 3, channel: .second, power: .off,
                                 hour: 23, minute: 30, days: Schedule.workdays)
    private var saved: Data {
        var data = empty
        data.replaceSubrange(15..<20, with: [0xF9, 23, 30, 1, 1])
        return data
    }

    @Test func clockAndWeekdayMapping() {
        #expect(now.clock == Data([0, 14, 32]))
        #expect(now.revision == [14, 32, 7])
        let sunday = DeviceTime(Date(timeIntervalSince1970: 1_704_067_199),
                                timeZone: TimeZone(secondsFromGMT: 0)!)
        #expect(sunday.clock == Data([6, 23, 59]))
        #expect(DeviceTime.label(sunday.clock) == "일 23:59")
        #expect(DeviceTime.label(Data([255, 255, 255])) == nil)
        #expect(DeviceTime.label(Data([0, 12, 60])) == nil)
        let seoul = DeviceTime(Date(timeIntervalSince1970: 1_704_067_199),
                               timeZone: TimeZone(secondsFromGMT: 9 * 3600)!)
        #expect(seoul.clock == Data([0, 8, 59]))
    }

    @Test func packetsAndSlots() throws {
        let put = try ScheduleChange.put(entry).packet(for: device, existing: [], now: now)
        #expect(put == Data([0, 3, 0xF9, 23, 30, 1, 1, 14, 32, 7]))
        #expect(try Schedule.read(empty, device: device) == [])
        #expect(try Schedule.read(saved, device: device) == [entry])
        var data = saved
        data.replaceSubrange(45..<50, with: [0xFF, 0, 0, 0, 0])
        let other = Schedule(id: 9, hour: 0)
        #expect(try Schedule.read(data, device: device) == [entry, other])
        let removal = ScheduleChange.remove(3)
        #expect(try removal.packet(for: device, existing: [entry, other], now: now) ==
                Data([1, 3, 0, 0, 0, 0, 0, 14, 32, 7]))
        #expect(try removal.packet(for: device, existing: [entry], now: now) ==
                Data([1, 3, 0, 0, 0, 0, 0, 255, 255, 255]))
    }

    @Test func oneBitPerWeekdayAndEnable() throws {
        for day in 0...6 {
            var item = Schedule(id: 0, days: [day], enabled: false)
            var packet = try ScheduleChange.put(item).packet(for: device, existing: [], now: now)
            #expect(packet[2] == UInt8(0x80 >> day))
            item.enabled = true
            packet = try ScheduleChange.put(item).packet(for: device, existing: [], now: now)
            #expect(packet[2] == UInt8(0x80 >> day) | 1)
        }
    }

    @Test func swapInversionAndManualAlternative() throws {
        var config = device
        config.swap = true
        config.invertFirst = true
        config.alternateOn = true
        var item = Schedule(id: 9, power: .off, hour: 0, days: Schedule.weekend, enabled: false)
        let packet = try ScheduleChange.put(item).packet(for: config, existing: [], now: now)
        #expect(packet == Data([0, 9, 6, 0, 0, 1, 0, 14, 32, 7]))
        var data = empty
        data.replaceSubrange(45..<50, with: packet[2..<7])
        #expect(try Schedule.read(data, device: config) == [item])
        item.channel = .second
        let other = try ScheduleChange.put(item).packet(for: config, existing: [], now: now)
        #expect(Array(other[5...6]) == [0, 1])
    }

    @Test func invalidValuesAndOverlaps() throws {
        var copy = Schedule(id: 4, channel: .second, power: .on, hour: 23, minute: 30, days: [0])
        #expect(copy.validationError(in: [entry]) != nil)
        copy.enabled = false
        #expect(copy.validationError(in: [entry]) == nil)
        copy.enabled = true
        copy.days = Schedule.weekend
        #expect(copy.validationError(in: [entry]) == nil)
        copy.channel = .first
        copy.days = Schedule.everyDay
        #expect(copy.validationError(in: [entry]) == nil)
        #expect(entry.validationError(in: [entry]) == nil)
        for bad in [Schedule(id: -1), Schedule(id: 10), Schedule(id: 0, days: []),
                    Schedule(id: 0, days: [7]), Schedule(id: 1, minute: 60), Schedule(id: 2, hour: 24)] {
            #expect(throws: ScheduleError.self) {
                try ScheduleChange.put(bad).packet(for: device, existing: [], now: now)
            }
        }
        let all = Schedule.slots.map { Schedule(id: $0) }
        #expect(ScheduleSnapshot(items: all, clock: now.clock).freeSlot == nil)
        #expect(ScheduleSnapshot(items: all.filter { $0.id != 7 }, clock: now.clock).freeSlot == 7)
        #expect(throws: ScheduleError.stale) { try ScheduleChange.remove(1).applying(to: [entry]) }
    }

    @Test func rejectsUnknownAndPartialDeviceData() {
        for bad in [Data(), Data(repeating: 255, count: 49), Data(repeating: 255, count: 51)] {
            #expect(throws: ScheduleError.invalidData) { try Schedule.read(bad, device: device) }
        }
        for (offset, value) in [(16, 24), (17, 60), (18, 2), (19, 3)] {
            var bad = saved
            bad[offset] = UInt8(value)
            #expect(throws: ScheduleError.invalidData) { try Schedule.read(bad, device: device) }
        }
    }

    @Test func addChecksClockAndReadback() throws {
        var transfer = ScheduleTransfer(operation: .change(.put(entry), original: []), device: device)
        #expect(transfer.step == .readTable)
        try transfer.advance(value: empty, now: now)
        #expect(transfer.step == .writeClock(now.clock))
        try transfer.advance()
        #expect(transfer.step == .readClock)
        var wrongClock = transfer
        #expect(throws: ScheduleError.clockMismatch) {
            try wrongClock.advance(value: Data([5, 0, 0]), now: now)
        }
        try transfer.advance(value: now.clock, now: now)
        #expect(transfer.step == .writeTimer(Data([0, 3, 0xF9, 23, 30, 1, 1, 14, 32, 7])))
        try transfer.advance()
        #expect(transfer.step == .verifyTable)
        var missing = transfer
        #expect(throws: ScheduleError.changeMismatch) { try missing.advance(value: empty) }
        try transfer.advance(value: saved)
        #expect(transfer.step == .finished(ScheduleSnapshot(items: [entry], clock: now.clock)))
    }

    @Test func staleViewAndUnrelatedChangesAreDetected() throws {
        var transfer = ScheduleTransfer(operation: .change(.remove(3), original: [entry]), device: device)
        #expect(throws: ScheduleError.stale) { try transfer.advance(value: empty) }
        #expect(transfer.step == .readTable)
        try transfer.advance(value: saved)
        #expect(transfer.step == .readClock)
        try transfer.advance(value: now.clock)
        #expect(transfer.step == .writeTimer(Data([1, 3, 0, 0, 0, 0, 0, 255, 255, 255])))
        try transfer.advance()
        var changed = empty
        changed.replaceSubrange(0..<5, with: [0xFF, 5, 30, 1, 1])
        #expect(throws: ScheduleError.changeMismatch) { try transfer.advance(value: changed) }
        try transfer.advance(value: empty)
        #expect(transfer.step == .finished(ScheduleSnapshot(items: [], clock: now.clock)))
    }

    @Test func readIsPassiveAndClockSyncLeavesEntriesAlone() throws {
        var read = ScheduleTransfer(operation: .load, device: device)
        try read.advance(value: saved)
        #expect(read.step == .readClock)
        let unset = Data([255, 255, 255])
        try read.advance(value: unset)
        #expect(read.step == .finished(ScheduleSnapshot(items: [entry], clock: unset)))
        var sync = ScheduleTransfer(operation: .syncClock, device: device)
        try sync.advance(value: saved, now: now)
        #expect(sync.step == .writeClock(now.clock))
        try sync.advance()
        try sync.advance(value: now.clock)
        #expect(sync.step == .finished(ScheduleSnapshot(items: [entry], clock: now.clock)))
    }
}
