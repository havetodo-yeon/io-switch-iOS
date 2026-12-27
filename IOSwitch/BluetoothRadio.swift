import CoreBluetooth

/// One foreground transaction at a time. Each central owns only its own callbacks.
@MainActor
final class BluetoothRadio: NSObject, Radio, @preconcurrency CBCentralManagerDelegate, @preconcurrency CBPeripheralDelegate {
    static let service = CBUUID(string: "150B")
    static let control = CBUUID(string: "15BA")
    static let battery = CBUUID(string: "15AA")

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

    private var targetID: UUID? {
        if case .verify(let candidate) = request { return candidate.id }
        return config?.id
    }

    func start(_ request: Request, device: Configuration?, receive: @escaping (Response) -> Void) {
        cancel()
        self.request = request
        self.config = device
        self.receive = receive
        central = CBCentralManager(delegate: self, queue: .main,
                                   options: [CBCentralManagerOptionShowPowerAlertKey: false])
        timeout(after: 30, result: .failure("Bluetooth 권한을 확인하고 다시 시도해 주세요."))
    }

    func cancel() {
        timer?.cancel()
        timer = nil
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
        cancel()
        callback?(response)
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
        peripheral.discoverServices(request == .battery ? nil : [Self.service])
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
        case .scan: break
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
        writeIfReady(peripheral)
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard peripheral === self.peripheral, characteristic === target, writeIssued else { return }
        finish(error == nil ? .written(acknowledged: true) : .failure("명령 전송을 확인하지 못했어요. 조명을 확인해 주세요."))
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard peripheral === self.peripheral, characteristic === target, request == .battery else { return }
        guard error == nil, let value = Self.batteryLevel(characteristic.value) else {
            finish(.failure("배터리 잔량을 확인하지 못했어요."))
            return
        }
        finish(.level(value))
    }
}
