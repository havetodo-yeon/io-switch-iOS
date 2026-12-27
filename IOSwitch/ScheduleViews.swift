import SwiftUI

struct SchedulesView: View {
    let switcher: Switcher
    let device: Configuration
    @State private var editing: Schedule?
    @Environment(\.dismiss) private var dismiss

    private var busy: Bool { switcher.pending != nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let error = switcher.error {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(Color.gold)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button("예약 다시 조회") { switcher.loadSchedules() }
                            .buttonStyle(WideButton(color: .gold))
                    }
                    if let snapshot = switcher.schedules {
                        header(snapshot)
                        if let notice = switcher.scheduleNotice, !busy {
                            Label(notice, systemImage: "checkmark.circle.fill")
                                .font(.subheadline).foregroundStyle(Color.mint)
                                .accessibilityIdentifier("scheduleNotice")
                        }
                        if snapshot.items.isEmpty {
                            VStack(spacing: 12) {
                                Image(systemName: "clock.badge.plus")
                                    .font(.system(size: 40))
                                    .foregroundStyle(Color.gold)
                                Text("등록된 예약이 없어요").font(.title3.bold())
                                Text("조명을 켤 시간과 끌 시간을\n각각 예약할 수 있어요.")
                                    .font(.subheadline).multilineTextAlignment(.center)
                                    .foregroundStyle(Color.subtitle)
                            }
                            .padding(.vertical, 36)
                            .accessibilityIdentifier("emptySchedules")
                        } else {
                            ForEach(snapshot.items.sorted(by: Schedule.timeOrder)) { entry in
                                row(entry)
                            }
                        }
                        if let slot = snapshot.freeSlot {
                            Button {
                                editing = Schedule(id: slot)
                            } label: {
                                Label("예약 추가", systemImage: "plus")
                            }
                            .buttonStyle(WideButton(color: .gold))
                            .accessibilityIdentifier("addSchedule")
                        } else {
                            Text("예약 10개를 모두 사용 중이에요. 기존 예약을 수정하거나 삭제해 주세요.")
                                .font(.subheadline)
                        }
                        clockPanel(snapshot)
                    }
                    if busy && switcher.schedules == nil && editing == nil {
                        ProgressView("스위처와 통신 중…")
                            .tint(.gold).padding(.vertical)
                    }
                }
                .padding(20)
                .disabled(busy)
            }
            .background(Color.night.ignoresSafeArea())
            .navigationTitle("조명 예약")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") {
                        switcher.cancel()
                        dismiss()
                    }
                    .disabled(busy && switcher.pending != .schedules(.load))
                    .accessibilityIdentifier("closeSchedules")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("새로고침", systemImage: "arrow.clockwise") { switcher.loadSchedules() }
                        .disabled(busy)
                        .accessibilityIdentifier("refreshSchedules")
                }
            }
            .overlay {
                if busy && switcher.schedules != nil && editing == nil {
                    ProgressView("본체 확인 중…")
                        .padding(24).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
                }
            }
        }
        .interactiveDismissDisabled(busy)
        .onAppear { switcher.loadSchedules() }
        .onDisappear { switcher.error = nil }
        .sheet(item: $editing) { entry in
            ScheduleEditor(switcher: switcher, device: device, entry: entry,
                           isNew: switcher.schedules?.items.contains { $0.id == entry.id } != true)
        }
    }

    private func header(_ snapshot: ScheduleSnapshot) -> some View {
        HStack {
            Label(switcher.demo ? "체험 모드" : "스위처 본체", systemImage: switcher.demo ? "play.circle" : "switch.2")
            Spacer()
            Text("\(snapshot.items.count) / 10").monospacedDigit()
                .accessibilityIdentifier("scheduleCount")
        }
        .font(.subheadline.bold())
        .foregroundStyle(Color.subtitle)
    }

    private func row(_ entry: Schedule) -> some View {
        let tint: Color = entry.channel == .first ? .gold : .mint
        let name = device.title(entry.channel)
        return HStack {
            Button { editing = entry } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Label("\(name) · \(entry.power.rawValue)",
                          systemImage: entry.power == .on ? "sun.max.fill" : "moon.fill")
                        .font(.subheadline.bold())
                        .foregroundStyle(tint)
                    Text(entry.timeLabel)
                        .font(.system(.largeTitle, design: .rounded, weight: .medium))
                        .monospacedDigit()
                    Text(entry.dayLabel).font(.subheadline).foregroundStyle(Color.subtitle)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .opacity(entry.enabled ? 1 : 0.55)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("schedule-\(entry.id)")
            .accessibilityHint("예약 수정 또는 삭제")
            Toggle("예약 활성화", isOn: Binding(get: { entry.enabled }, set: { enabled in
                var changed = entry
                changed.enabled = enabled
                switcher.updateSchedule(.put(changed))
            }))
            .labelsHidden()
            .tint(tint)
            .accessibilityLabel("\(name) \(entry.timeLabel) 예약")
            .accessibilityIdentifier("enabled-\(entry.id)")
        }
        .padding(18)
        .background(Color.panel, in: RoundedRectangle(cornerRadius: 22))
    }

    private func clockPanel(_ snapshot: ScheduleSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(DeviceTime.label(snapshot.clock) ?? "미설정", systemImage: "clock")
                    .font(.headline.monospacedDigit())
                Spacer()
                Button("시간 맞추기") { switcher.syncClock() }
                    .font(.subheadline.bold())
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("syncClock")
            }
            Text(switcher.demo ? "체험용 예약은 실제로 실행되지 않아요. 체험을 종료하면 사라집니다." :
                 "마지막으로 조회한 본체 시각입니다. 예약을 켜거나 활성 예약을 저장하면 모든 예약에 쓰이는 본체 시계를 iPhone 시간에 맞춥니다.")
                .foregroundStyle(Color.subtitle)
                .font(.footnote).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 18).padding(.vertical, 12)
        .background(Color.panel, in: RoundedRectangle(cornerRadius: 22))
    }
}

private extension Schedule {
    static func timeOrder(_ a: Schedule, _ b: Schedule) -> Bool {
        (a.hour, a.minute, a.id) < (b.hour, b.minute, b.id)
    }
}

private struct ScheduleEditor: View {
    let switcher: Switcher
    let device: Configuration
    @State var entry: Schedule
    let isNew: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var submitting = false
    @State private var confirmDelete = false

    private var reason: String? { entry.validationError(in: switcher.schedules?.items ?? []) }
    private var tint: Color { entry.channel == .first ? .gold : .mint }
    private var busy: Bool { switcher.pending != nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(spacing: 12) {
                        Picker("스위치", selection: $entry.channel) {
                            ForEach(Channel.allCases) { channel in
                                Text(device.title(channel)).tag(channel)
                            }
                        }
                        .accessibilityIdentifier("scheduleChannel")
                        Picker("동작", selection: $entry.power) {
                            Text("켜기").tag(Power.on)
                            Text("끄기").tag(Power.off)
                        }
                        .accessibilityIdentifier("schedulePower")
                    }
                    .pickerStyle(.segmented)
                    timePicker
                    weekdayPicker
                    if !isNew {
                        Toggle("예약 활성화", isOn: $entry.enabled).tint(tint)
                    }
                    if let problem = switcher.error ?? reason {
                        Label(problem, systemImage: "exclamationmark.circle")
                            .foregroundStyle(Color.gold)
                            .font(.subheadline)
                        if switcher.schedules == nil {
                            Button("목록으로 돌아가 다시 조회") {
                                dismiss()
                                switcher.loadSchedules()
                            }
                        }
                    } else {
                        Text("\(entry.dayLabel) \(entry.timeLabel) · \(device.title(entry.channel)) \(entry.power.rawValue)")
                            .font(.headline).foregroundStyle(tint)
                        Text(switcher.demo ? "체험 모드에서는 본체에 저장하지 않아요." :
                             (entry.enabled ? "저장하면 스위처의 시계를 iPhone 시간에 맞추고 매주 선택한 요일에 반복합니다." :
                                "예약을 다시 켜기 전까지 실행되지 않아요."))
                            .font(.footnote).foregroundStyle(Color.subtitle).lineSpacing(3)
                    }
                    if !isNew {
                        Button("예약 삭제", role: .destructive) { confirmDelete = true }
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .accessibilityIdentifier("deleteSchedule")
                            .disabled(switcher.schedules == nil)
                    }
                }
                .padding(20)
                .disabled(busy)
            }
            .background(Color.night.ignoresSafeArea())
            .navigationTitle(isNew ? "예약 추가" : "예약 수정")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") { dismiss() }.disabled(busy)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장") { submit(.put(entry)) }
                        .disabled(busy || reason != nil || switcher.schedules == nil)
                        .accessibilityIdentifier("saveSchedule")
                }
            }
            .overlay {
                if busy {
                    ProgressView("본체에서 확인 중…")
                        .padding(24).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
                }
            }
            .confirmationDialog("이 예약을 삭제할까요?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("삭제", role: .destructive) { submit(.remove(entry.id)) }
            } message: {
                Text("저장된 이 예약 한 개만 삭제합니다.")
            }
        }
        .interactiveDismissDisabled(busy)
        .onChange(of: submitting && !busy) { _, completed in
            guard completed else { return }
            submitting = false
            if switcher.error == nil { dismiss() }
        }
    }

    private func submit(_ change: ScheduleChange) {
        submitting = true
        switcher.updateSchedule(change)
    }

    private var timePicker: some View {
        HStack(spacing: 0) {
            Picker("시", selection: $entry.hour) {
                ForEach(0..<24, id: \.self) { Text(String(format: "%02d시", $0)).tag($0) }
            }
            .accessibilityIdentifier("scheduleHour")
            Picker("분", selection: $entry.minute) {
                ForEach(0..<60, id: \.self) { Text(String(format: "%02d분", $0)).tag($0) }
            }
            .accessibilityIdentifier("scheduleMinute")
        }
        .pickerStyle(.wheel)
        .frame(height: 164).clipped()
        .background(Color.panel, in: RoundedRectangle(cornerRadius: 22))
    }

    private var weekdayPicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("반복 요일").font(.headline)
            HStack(spacing: 4) {
                ForEach(0..<7, id: \.self) { day in
                    let selected = entry.days.contains(day)
                    Button {
                        if selected { entry.days.remove(day) } else { entry.days.insert(day) }
                    } label: {
                        Text(Schedule.weekdays[day]).font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .foregroundStyle(selected ? Color.night : Color.subtitle)
                            .background(selected ? tint : Color.panel, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .accessibilityLabel("\(Schedule.weekdays[day])요일")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("day-\(day)")
                }
            }
            HStack {
                preset("매일", Schedule.everyDay)
                preset("평일", Schedule.workdays)
                preset("주말", Schedule.weekend)
            }
        }
    }

    private func preset(_ label: String, _ days: Set<Int>) -> some View {
        Button(label) { entry.days = days }
            .font(.subheadline.bold()).foregroundStyle(entry.days == days ? tint : Color.subtitle)
            .frame(maxWidth: .infinity, minHeight: 44)
    }
}
