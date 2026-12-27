import CoreBluetooth

/// One foreground transaction at a time. Each central owns only its own callbacks.
@MainActor
final class BluetoothRadio: NSObject, Radio, @preconcurrency CBCentralManagerDelegate, @preconcurrency CBPeripheralDelegate {
    static let service = CBUUID(string: "150B")
    static let control = CBUUID(string: "15BA")
    static let battery = CBUUID(string: "15AA")
    static let timerService = CBUUID(string: "150C")
    static let infoService = CBUUID(string: "150E")
    static let timerTable = CBUUID(string: "25CA")
    static let timerOperation = CBUUID(string: "15CA")
    static let deviceClock = CBUUID(string: "45EA")

    static func matches(name: String, services: [CBUUID]) -> Bool {
        name.uppercased().contains("SWITCHER") || services.contains(service)
    }

    static func batteryLevel(_ data: Data?) -> Int? {
        guard let byte = data?.first, byte <= 100 else { return nil }
        return Int(byte)
    }

    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var request: Request?
    private var config: Configuration?
    private var receive: ((Response) -> Void)?
    private var timer: Task<Void, Never>?
    private var target: CBCharacteristic?
    private var remaining = 0
    private var started = false
    private var writeIssued = false
    private var transfer: ScheduleTransfer?
    private var scheduleChars: [CBUUID: CBCharacteristic] = [:]
    private var deferredRead: Task<Void, Never>?

    private var targetID: UUID? {
        if case .verify(let candidate) = request { return candidate.id }
        return config?.id
    }

    func start(_ request: Request, device: Configuration?, receive: @escaping (Response) -> Void) {
        cancel()
        self.request = request
        self.config = device
        self.receive = receive
        if case .schedules(let operation) = request, let device {
            transfer = ScheduleTransfer(operation: operation, device: device)
        }
        central = CBCentralManager(delegate: self, queue: .main,
                                   options: [CBCentralManagerOptionShowPowerAlertKey: false])
        timeout(after: 30, result: .failure("Bluetooth 권한을 확인하고 다시 시도해 주세요."))
    }

    func cancel() {
        timer?.cancel()
        timer = nil
        deferredRead?.cancel()
        deferredRead = nil
        transfer = nil
        scheduleChars = [:]
        central?.delegate = nil
        peripheral?.delegate = nil
        if central?.state == .poweredOn {
            if central?.isScanning == true { central?.stopScan() }
            if let peripheral { central?.cancelPeripheralConnection(peripheral) }
        }
        receive = nil
        target = nil
        central = nil
        peripheral = nil
        config = nil
        request = nil
        started = false
        writeIssued = false
        remaining = 0
    }

    private func finish(_ response: Response) {
        let callback = receive
        let wasSaving = transfer?.step == .verifyTable || (transfer != nil && writeIssued)
        cancel()
        if case .failure = response, wasSaving {
            callback?(.failure("변경 결과를 확인하지 못했어요. 본체에 반영됐을 수 있으니 예약을 다시 조회해 주세요."))
        } else {
            callback?(response)
        }
    }

    private func timeout(after seconds: Double, result: Response) {
        timer?.cancel()
        timer = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            self?.finish(result)
        }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central === self.central, let request else { return }
        switch central.state {
        case .poweredOn:
            guard !started else { return }
            started = true
            if request == .scan {
                // Some devices advertise only the local name.
                central.scanForPeripherals(withServices: nil)
                timeout(after: 10, result: .scanEnded)
                return
            }
            guard let id = targetID else {
                finish(.failure("먼저 스위처를 등록해 주세요."))
                return
            }
            if let device = central.retrievePeripherals(withIdentifiers: [id]).first {
                connect(device, using: central)
            } else {
                // iOS may have evicted a previously discovered peripheral. Never substitute
                // a different switcher just because it advertises the same model name.
                central.scanForPeripherals(withServices: nil)
                timeout(after: 8, result: .failure("기기를 찾을 수 없어요. 가까이에서 다시 검색해 등록해 주세요."))
            }
        case .poweredOff:
            finish(.failure("iPhone의 Bluetooth를 켜고 다시 시도해 주세요."))
        case .unauthorized:
            finish(.failure("설정에서 내 스위처의 Bluetooth 접근을 허용해 주세요."))
        case .unsupported:
            finish(.failure("이 환경에서는 Bluetooth를 사용할 수 없어요. 실제 iPhone에서 연결해 주세요."))
        case .resetting, .unknown:
            if started { finish(.failure("Bluetooth 연결이 초기화됐어요. 다시 시도해 주세요.")) }
        @unknown default:
            finish(.failure("Bluetooth 상태를 확인할 수 없어요."))
        }
    }

    private func connect(_ device: CBPeripheral, using central: CBCentralManager) {
        peripheral = device
        device.delegate = self
        central.connect(device)
        timeout(after: 12, result: .failure("연결 시간이 초과됐어요. 스위처 가까이에서 다시 시도해 주세요."))
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard central === self.central else { return }
        if request != .scan {
            guard self.peripheral == nil, peripheral.identifier == targetID else { return }
            central.stopScan()
            connect(peripheral, using: central)
            return
        }
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name ?? ""
        let ids = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        guard Self.matches(name: name, services: ids) else { return }
        let item = Candidate(id: peripheral.identifier, name: name.isEmpty ? "I/O 스위처" : name,
                             rssi: RSSI.intValue)
        receive?(.found(item))
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard central === self.central, peripheral === self.peripheral else { return }
        timeout(after: 8, result: .failure("스위처가 응답하지 않아요. 가까이에서 다시 시도해 주세요."))
        if transfer != nil {
            peripheral.discoverServices([Self.timerService, Self.infoService])
        } else {
            peripheral.discoverServices(request == .battery ? nil : [Self.service])
        }
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard central === self.central, peripheral === self.peripheral else { return }
        finish(.failure("연결할 수 없어요. 다른 앱에서 스위처 연결을 끊고 다시 시도해 주세요."))
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard central === self.central, peripheral === self.peripheral else { return }
        finish(.failure("연결이 끊겼어요. 전등 상태를 확인해 주세요."))
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral === self.peripheral else { return }
        if transfer != nil {
            let services = (peripheral.services ?? []).filter {
                $0.uuid == Self.timerService || $0.uuid == Self.infoService
            }
            guard error == nil, services.contains(where: { $0.uuid == Self.timerService }) else {
                finish(.failure("이 기기에서 내장 예약 서비스를 찾지 못했어요."))
                return
            }
            remaining = services.count
            for service in services {
                let ids = service.uuid == Self.timerService ? [Self.timerTable, Self.timerOperation] : [Self.deviceClock]
                peripheral.discoverCharacteristics(ids, for: service)
            }
            return
        }
        let battery = request == .battery
        let services = (peripheral.services ?? []).filter { battery || $0.uuid == Self.service }
        guard error == nil, !services.isEmpty else {
            finish(.failure("스위처 서비스를 찾지 못했어요. 아이오 스위처가 맞는지 확인해 주세요."))
            return
        }
        remaining = services.count
        for service in services {
            peripheral.discoverCharacteristics([battery ? Self.battery : Self.control], for: service)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService,
                    error: Error?) {
        guard peripheral === self.peripheral, target == nil, let request else { return }
        let battery = request == .battery
        remaining -= 1
        if let transfer {
            if error == nil {
                for item in service.characteristics ?? [] {
                    let valid = service.uuid == Self.timerService
                        ? item.uuid == Self.timerTable || item.uuid == Self.timerOperation
                        : service.uuid == Self.infoService && item.uuid == Self.deviceClock
                    if valid { scheduleChars[item.uuid] = item }
                }
            }
            guard remaining == 0 else { return }
            if case .change = transfer.operation,
               !canWrite(scheduleChars[Self.timerOperation]) {
                finish(.failure("본체에서 예약 쓰기 기능을 찾지 못했어요."))
                return
            }
            if transfer.operation.needsClock,
               !canWrite(scheduleChars[Self.deviceClock]) ||
               scheduleChars[Self.deviceClock]?.properties.contains(.read) != true {
                finish(.failure("본체 시간을 설정하고 확인할 수 없어요."))
                return
            }
            runScheduleStep(peripheral)
            return
        }
        guard error == nil, let characteristic = service.characteristics?.first(where: {
            if battery { return $0.uuid == Self.battery && $0.properties.contains(.read) }
            return service.uuid == Self.service && $0.uuid == Self.control &&
                !$0.properties.isDisjoint(with: [.write, .writeWithoutResponse])
        }) else {
            if remaining == 0 {
                finish(.failure(battery ? "이 스위처에서 배터리를 읽을 수 없어요." : "호환되는 스위처 제어 기능을 찾지 못했어요."))
            }
            return
        }
        target = characteristic
        switch request {
        case .verify: finish(.verified)
        case .battery: peripheral.readValue(for: characteristic)
        case .power: writeIfReady(peripheral)
        case .scan, .schedules: break
        }
    }

    private func canWrite(_ item: CBCharacteristic?) -> Bool {
        guard let item else { return false }
        return !item.properties.isDisjoint(with: [.write, .writeWithoutResponse])
    }

    private func runScheduleStep(_ peripheral: CBPeripheral) {
        guard let transfer else { return }
        let id: CBUUID
        var data: Data?
        switch transfer.step {
        case .readTable, .verifyTable: id = Self.timerTable
        case .readClock: id = Self.deviceClock
        case .writeClock(let time):
            id = Self.deviceClock
            data = time
        case .writeTimer(let mutation):
            id = Self.timerOperation
            data = mutation
        case .finished(let snapshot):
            finish(.schedules(snapshot))
            return
        }
        timeout(after: 8, result: .failure("예약 통신 시간이 초과됐어요."))
        guard let item = scheduleChars[id], data != nil || item.properties.contains(.read) else {
            if id == Self.deviceClock && !transfer.operation.needsClock {
                advanceSchedule(peripheral)
            } else {
                finish(.failure("스위처에서 예약 데이터를 읽을 수 없어요."))
            }
            return
        }
        target = item
        guard let data else {
            peripheral.readValue(for: item)
            return
        }
        let ack = item.properties.contains(.write)
        guard !writeIssued, ack || peripheral.canSendWriteWithoutResponse else { return }
        writeIssued = true
        peripheral.writeValue(data, for: item, type: ack ? .withResponse : .withoutResponse)
        if !ack {
            // A write without a response is never considered success on its own.
            deferredRead = Task { [weak self, weak peripheral] in
                do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
                guard let self, let peripheral, peripheral === self.peripheral else { return }
                self.advanceSchedule(peripheral)
            }
        }
    }

    private func advanceSchedule(_ peripheral: CBPeripheral, value: Data = Data()) {
        do {
            try transfer?.advance(value: value)
            writeIssued = false
            target = nil
            runScheduleStep(peripheral)
        } catch {
            finish(.failure(error.localizedDescription))
        }
    }

    private func writeIfReady(_ peripheral: CBPeripheral) {
        guard !writeIssued, let target, let config, case let .power(channel, power) = request else { return }
        let acknowledged = target.properties.contains(.write)
        guard acknowledged || peripheral.canSendWriteWithoutResponse else { return }
        // Never repeat an ambiguous write. A repeated motor press can move the switch twice.
        writeIssued = true
        peripheral.writeValue(config.command(channel, power), for: target,
                              type: acknowledged ? .withResponse : .withoutResponse)
        if acknowledged {
            timeout(after: 5, result: .failure("응답이 없어요. 다시 누르기 전에 조명을 확인해 주세요."))
        } else {
            // Allow the outgoing packet to drain before closing the connection.
            timeout(after: 0.5, result: .written(acknowledged: false))
        }
    }

    func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        guard peripheral === self.peripheral else { return }
        if let transfer {
            switch transfer.step {
            case .writeClock, .writeTimer:
                if !writeIssued { runScheduleStep(peripheral) }
            default: break
            }
            return
        }
        writeIfReady(peripheral)
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard peripheral === self.peripheral, characteristic === target, writeIssued else { return }
        if transfer != nil {
            guard error == nil else {
                finish(.failure("본체에 쓰는 중 오류가 발생했어요."))
                return
            }
            advanceSchedule(peripheral)
            return
        }
        finish(error == nil ? .written(acknowledged: true) : .failure("명령 전송을 확인하지 못했어요. 조명을 확인해 주세요."))
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard peripheral === self.peripheral, characteristic === target else { return }
        if let transfer {
            guard !writeIssued else { return }
            if error != nil || characteristic.value == nil {
                if characteristic.uuid == Self.deviceClock && !transfer.operation.needsClock {
                    advanceSchedule(peripheral)
                } else {
                    finish(.failure("스위처에서 데이터를 읽지 못했어요."))
                }
                return
            }
            advanceSchedule(peripheral, value: characteristic.value ?? Data())
            return
        }
        guard request == .battery else { return }
        guard error == nil, let value = Self.batteryLevel(characteristic.value) else {
            finish(.failure("배터리 잔량을 확인하지 못했어요."))
            return
        }
        finish(.level(value))
    }
}
