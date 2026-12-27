import SwiftUI

@main
struct IOSwitchApp: App {
    @State private var switcher = Switcher(radio: BluetoothRadio())

    var body: some Scene {
        WindowGroup {
            RemoteView(switcher: switcher)
                .preferredColorScheme(.dark)
                .tint(.gold)
        }
    }
}

struct RemoteView: View {
    @Bindable var switcher: Switcher
    @Environment(\.scenePhase) private var phase
    @State private var showSearch = false
    @State private var editing: Configuration?
    @State private var scheduleDevice: Configuration?

    @ViewBuilder private var content: some View {
        if let device = switcher.device {
            remote(device)
        } else {
            welcome
        }
    }

    private var page: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 18) { content }
                .frame(maxWidth: 520, minHeight: max(0, geometry.size.height - 40), alignment: .top)
                .padding(20)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Color.night.ignoresSafeArea())
    }

    private var showingError: Binding<Bool> {
        Binding(get: { switcher.error != nil && !showSearch && scheduleDevice == nil },
                set: { if !$0 { switcher.error = nil } })
    }

    var body: some View {
        page
        .sheet(isPresented: $showSearch) {
            SearchView(switcher: switcher)
        }
        .sheet(item: $editing) { config in
            SettingsView(switcher: switcher, config: config)
        }
        .sheet(item: $scheduleDevice) { device in
            SchedulesView(switcher: switcher, device: device)
        }
        .onChange(of: phase) { _, phase in
            if phase == .background {
                if switcher.pending != nil {
                    switcher.cancel()
                    switcher.error = "앱이 백그라운드로 이동해 작업을 중단했어요. 스위처 상태를 확인해 주세요."
                }
            }
        }
        .alert("스위처 확인", isPresented: showingError) {
            Button("확인", role: .cancel) {}
            Button("앱 설정 열기") { openSettings() }
        } message: {
            Text(switcher.error ?? "")
        }
    }

    @ViewBuilder
    private var welcome: some View {
        HStack(spacing: 9) {
            Image(systemName: "switch.2")
                .font(.title2.bold()).foregroundStyle(Color.gold)
            Text("내 스위처").font(.title3.bold())
            Spacer()
        }
        Spacer(minLength: 8)
        Room(ceiling: true, desk: true)
        VStack(spacing: 14) {
            Text("두 스위치를\n한 화면에서")
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .lineSpacing(2)
            Text("아이오 2구 스위처를 iPhone에 연결하세요.\n인터넷 없이 Bluetooth로 조명을 제어해요.")
                .font(.subheadline)
                .lineSpacing(5)
                .foregroundStyle(Color.subtitle)
        }
        .multilineTextAlignment(.center)
        .padding(.top, 10)
        Spacer(minLength: 12)
        VStack(spacing: 6) {
            Button {
                showSearch = true
            } label: {
                Label("스위처 찾기", systemImage: "antenna.radiowaves.left.and.right")
            }
            .buttonStyle(WideButton(color: .gold))
            .accessibilityIdentifier("find")
            Button("연결 없이 체험하기") { switcher.preview() }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.subtitle)
                .frame(minHeight: 48)
                .accessibilityIdentifier("preview")
        }
    }

    @ViewBuilder
    private func remote(_ device: Configuration) -> some View {
        HStack {
            Text("내 스위처").font(.largeTitle.bold())
            Spacer()
            Button { scheduleDevice = device } label: {
                Label("예약", systemImage: "clock")
                    .font(.headline)
                    .padding(.horizontal, 15)
                    .frame(minHeight: 44)
                    .background(Color.panel, in: Capsule())
            }
            .accessibilityIdentifier("schedules")
            .disabled(switcher.pending != nil)
            Button { editing = device } label: {
                Image(systemName: "gearshape")
                    .font(.title3)
                    .frame(width: 44, height: 44)
                    .background(Color.panel, in: Circle())
            }
            .tint(.white)
            .disabled(switcher.pending != nil)
            .accessibilityLabel("스위처 설정")
            .accessibilityIdentifier("settings")
        }
        VStack(spacing: 6) {
            Room(ceiling: switcher.last[.first]?.power == .on, desk: switcher.last[.second]?.power == .on)
            HStack(spacing: 8) {
                Image(systemName: switcher.demo ? "play.circle" : "switch.2")
                Text(switcher.demo ? "체험 모드" : device.advertisedName)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Button { switcher.readBattery() } label: {
                    if switcher.pending == .battery {
                        HStack { ProgressView(); Text("조회 중") }
                    } else if let reading = switcher.battery {
                        HStack(spacing: 5) {
                            Image(systemName: reading.level <= 15 ? "battery.25percent" : "battery.100percent")
                                .foregroundStyle(reading.level <= 15 ? Color.gold : Color.mint)
                            Text("\(reading.level)%")
                            Text(reading.time, style: .time).font(.caption2)
                        }
                    } else {
                        Label("배터리 확인", systemImage: "battery.50percent")
                    }
                }
                .frame(minHeight: 44)
                .accessibilityIdentifier("battery")
                .disabled(switcher.pending != nil)
            }
            .font(.subheadline.weight(.medium))
            .tint(.white)
            .foregroundStyle(Color.subtitle)
            .padding(.horizontal, 6)
        }
        .padding(.bottom, -10)

        ForEach(Channel.allCases) { channel in
            ChannelView(switcher: switcher, channel: channel, title: device.title(channel))
        }
        if switcher.demo {
            Button("체험 종료") { switcher.forget() }
                .font(.subheadline.bold())
                .frame(minHeight: 44)
                .accessibilityIdentifier("exitDemo")
        } else if switcher.pending != nil {
            Button("연결 취소") { switcher.cancel() }
                .frame(minHeight: 44)
        } else {
            Label("그림은 마지막 명령을 보여 줍니다.\n실제 조명 상태와 다를 수 있어요.", systemImage: "info.circle")
                .font(.footnote)
                .lineSpacing(3)
                .foregroundStyle(Color.subtitle)
        }
    }
}

private struct ChannelView: View {
    let switcher: Switcher
    let channel: Channel
    let title: String
    private var accent: Color { channel == .first ? .gold : .mint }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    heading
                    Spacer()
                    status.fixedSize()
                }
                VStack(alignment: .leading, spacing: 8) { heading; status }
            }
            HStack(spacing: 10) {
                button(.on)
                button(.off)
            }
        }
        .padding(18)
        .background(Color.panel, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .sensoryFeedback(.impact(weight: .light), trigger: switcher.last[channel]?.time) { _, value in value != nil }
    }

    private var heading: some View {
        HStack(spacing: 10) {
            Image(systemName: channel == .first ? "lightbulb.fill" : "lamp.desk.fill")
                .foregroundStyle(accent)
                .frame(width: 24)
            Text(title).font(.title3.bold()).lineLimit(2)
        }
    }

    private var status: some View {
        Group {
            if case .power(let active, let power) = switcher.pending, active == channel {
                Text("\(power.rawValue) 전송 중…")
            } else if let receipt = switcher.last[channel] {
                let state = switcher.demo ? "체험" : (receipt.acknowledged ? "전송" : "응답 미확인")
                Text("\(receipt.power.rawValue) \(state) · \(receipt.time, style: .time)")
            } else {
                Text("보낸 명령 없음")
            }
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(Color.subtitle)
        .accessibilityIdentifier("status-\(channel.id)")
    }

    private func button(_ power: Power) -> some View {
        Button {
            switcher.send(channel, power)
        } label: {
            if switcher.pending == .power(channel, power) {
                ProgressView().tint(power == .on ? Color.night : .white)
            } else {
                Label(power.rawValue, systemImage: power == .on ? "sun.max.fill" : "moon.fill")
            }
        }
        .buttonStyle(WideButton(color: power == .on ? accent : .secondaryButton, lightText: power == .off))
        .accessibilityLabel("\(title) \(power.rawValue)")
        .accessibilityIdentifier("channel-\(channel.id)-\(power == .on ? "on" : "off")")
        .disabled(switcher.pending != nil)
    }
}

struct WideButton: ButtonStyle {
    let color: Color
    var lightText = false

    func makeBody(configuration: Self.Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(lightText ? Color.white : .night)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(color, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}

@MainActor
func openSettings() {
    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
}
