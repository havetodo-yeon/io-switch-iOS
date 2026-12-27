import SwiftUI

struct SearchView: View {
    let switcher: Switcher
    @Environment(\.dismiss) private var dismiss

    private var checking: Bool {
        if case .verify = switcher.pending { return true }
        return false
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    Image(systemName: "antenna.radiowaves.left.and.right")
                        .font(.system(size: 44))
                        .foregroundStyle(Color.gold)
                        .symbolEffect(.pulse, isActive: switcher.pending != nil)
                        .padding(.top, 32)
                    if checking {
                        Text("스위처 확인 중…").font(.title2.bold())
                        Text("전등을 움직이지 않고 연결을 확인합니다.")
                    } else if let error = switcher.error {
                        Text(error).foregroundStyle(.white)
                        Button("앱 설정 열기") { openSettings() }
                    } else {
                        Text(switcher.pending == .scan ? "주변 스위처 찾는 중…" :
                                (switcher.candidates.isEmpty ? "검색된 스위처가 없어요" : "내 스위처를 선택하세요"))
                            .font(.title2.bold())
                        Text("스위처 가까이에서 검색하세요.\n다른 앱이 연결 중이면 먼저 연결을 끊어 주세요.")
                    }
                    ForEach(switcher.candidates) { item in
                        Button { switcher.choose(item) } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(item.name).font(.headline)
                                    Text("ID \(item.id.uuidString.prefix(8))").font(.caption.monospaced())
                                        .foregroundStyle(Color.subtitle)
                                }
                                Spacer()
                                if switcher.pending == .verify(item) {
                                    ProgressView()
                                } else {
                                    if item.rssi < 0 { Text("\(item.rssi) dBm").font(.caption) }
                                    Image(systemName: "chevron.right")
                                }
                            }
                            .padding()
                            .background(Color.panel, in: RoundedRectangle(cornerRadius: 16))
                        }
                        .disabled(checking)
                    }
                    if switcher.pending == nil {
                        Button("다시 검색") { switcher.scan() }
                            .buttonStyle(WideButton(color: .gold))
                    }
                }
                .foregroundStyle(Color.subtitle)
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .padding(20)
            }
            .background(Color.night.ignoresSafeArea())
            .navigationTitle("스위처 찾기")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") { dismiss() }
                }
            }
        }
        .onAppear { switcher.scan() }
        .onChange(of: switcher.device) { _, new in if new != nil { dismiss() } }
        .onDisappear { switcher.cancel() }
    }
}

struct SettingsView: View {
    let switcher: Switcher
    @State var config: Configuration
    @State private var confirming = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("스위치 1", text: $config.firstName)
                        .accessibilityIdentifier("firstName")
                    Toggle("켜기·끄기 반전", isOn: $config.invertFirst)
                } header: {
                    Label("첫 번째 스위치", systemImage: "lightbulb.fill").foregroundStyle(Color.gold)
                }
                Section {
                    TextField("스위치 2", text: $config.secondName)
                        .accessibilityIdentifier("secondName")
                    Toggle("켜기·끄기 반전", isOn: $config.invertSecond)
                } header: {
                    Label("두 번째 스위치", systemImage: "lamp.desk.fill").foregroundStyle(Color.mint)
                }
                Section {
                    Toggle("스위치 순서 바꾸기", isOn: $config.swap)
                        .accessibilityIdentifier("swap")
                } footer: {
                    Text("다른 쪽 스위치가 움직일 때 켜세요. 이름과 켜기·끄기 반전 설정은 화면 순서를 따릅니다.")
                }
                Section {
                    DisclosureGroup("기기 호환성") {
                        Toggle("두 번째 구동부에 05 사용", isOn: $config.alternateOn)
                        Text("기본 켜기 명령은 02입니다. 기기의 두 번째 구동부만 켜지지 않을 때 기존 Android 앱의 05 명령을 시험할 수 있어요. 끄기 명령은 03으로 유지됩니다.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Section {
                    LabeledContent("기기", value: config.advertisedName)
                    if !switcher.demo {
                        LabeledContent("식별자", value: String(config.id.uuidString.prefix(8)))
                        Button("기기 등록 해제", role: .destructive) { confirming = true }
                    }
                } footer: {
                    Text(switcher.demo ? "체험 중 변경한 설정은 체험 종료 시 사라집니다." :
                            "등록 정보와 설정은 이 iPhone에 저장됩니다. 설정을 변경하면 마지막 명령 표시가 초기화됩니다.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.night.ignoresSafeArea())
            .navigationTitle("스위처 설정")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장") {
                        config.firstName = String(config.title(.first).prefix(18))
                        config.secondName = String(config.title(.second).prefix(18))
                        switcher.save(config)
                        dismiss()
                    }
                    .accessibilityIdentifier("save")
                }
            }
            .confirmationDialog("스위처 등록을 해제할까요?", isPresented: $confirming, titleVisibility: .visible) {
                Button("등록 해제", role: .destructive) {
                    switcher.forget()
                    dismiss()
                }
            } message: {
                Text("iPhone에서만 기기 정보를 지웁니다. 본체에 저장한 예약은 계속 실행됩니다. 원치 않는 예약은 먼저 예약 화면에서 꺼 주세요.")
            }
        }
    }
}
