# 내 스위처

아이오(I/O) 2구 스위처 한 대의 두 스위치를 iPhone에서 각각 켜고 끄는 SwiftUI 앱입니다. 블루투스 범위 안에서 iPhone과 스위처가 직접 통신합니다. 사용 중 PC, Wi-Fi, 인터넷, 회원 가입이 필요 없습니다.

| 첫 실행 | 2구 리모컨 체험 | 스위처 설정 |
| --- | --- | --- |
| ![스위처 찾기](docs/welcome.png) | ![체험용 조명 두 개를 조작하는 화면](docs/remote.png) | ![스위치 이름과 방향 설정](docs/settings.png) |

## iPhone에 설치하기

1. Mac에서 [IOSwitch.xcodeproj](IOSwitch.xcodeproj)를 열고 상단 실행 스킴으로 **IOSwitch**를 선택합니다. iOS 17 이상을 대상으로 합니다. 외부 라이브러리는 없습니다.
2. Xcode → Settings → Apple Accounts에서 Apple 계정으로 로그인합니다. 왼쪽의 파란 프로젝트 아이콘을 선택하고 **TARGETS → IOSwitch → Signing & Capabilities → Team**에서 본인의 팀을 선택합니다. 자동 서명을 유지합니다. 식별자 중복 오류가 나면 앱의 Bundle Identifier를 고유한 값으로 바꿉니다.
3. iPhone을 Mac에 연결하고 신뢰 요청을 확인합니다. 개발자 모드를 요구하면 iPhone의 **설정 → 개인정보 보호 및 보안 → 개발자 모드**에서 안내를 따릅니다.
4. 실행 대상으로 연결한 iPhone을 선택하고 **⌘R**을 누릅니다. 설치가 끝나면 Mac을 분리해도 됩니다. 개인 개발 서명의 유효 기간이 지나면 Xcode에서 다시 실행합니다.

[Apple의 실제 기기 실행 안내](https://developer.apple.com/documentation/xcode/running-your-app-on-simulated-or-physical-devices)와 [개발자 모드 안내](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device)를 참고하세요.

## 처음 연결하기

1. 아이오 스위처 옆에서 **스위처 찾기**를 누르고 Bluetooth 접근을 허용합니다. 등록 전에 화면만 살펴보려면 **연결 없이 체험하기**를 누릅니다. 체험 중에는 Bluetooth를 사용하지 않습니다.
2. 목록에서 본인 기기(예: `SWITCHER_M`)를 고릅니다. 같은 이름의 기기가 여러 대라면 다른 기기의 전원을 잠시 꺼서 구별하세요. 신호 세기만으로 기기를 식별할 수는 없습니다.
3. 등록 과정에서는 제어 기능 유무만 확인합니다. 등록 후 각 버튼을 **하나씩** 눌러 어떤 전등이 움직이는지 확인합니다. 스위치 1의 켜기·끄기와 스위치 2의 켜기·끄기를 모두 시험합니다.
4. 톱니바퀴에서 실제 전등에 맞는 이름을 입력합니다. 다른 쪽이 움직이면 **스위치 순서 바꾸기**, 동작 방향이 다르면 해당 행의 **켜기·끄기 반전**을 사용합니다.
5. **배터리 확인**을 누르면 잔량과 조회 시각이 나옵니다. 다시 탭하면 갱신합니다.

### 동작 범위

- 기기 식별자와 이름, 스위치 설정은 iPhone의 앱 설정에 저장합니다. **기기 등록 해제**는 앱의 저장 정보만 지웁니다. 본체의 예약이나 설정을 변경하지 않습니다.
- 각 버튼은 한 번에 명령 하나를 보냅니다. 다른 작업이 진행 중이면 새 입력은 받지 않습니다. 응답이 없을 때 자동으로 명령을 반복하지 않습니다.
- 그림과 전송 기록은 앱을 실행한 동안 보낸 명령을 나타냅니다. 실제 전등의 상태를 읽는 기능은 없습니다. ‘전송’은 기기의 쓰기 응답을 받았다는 뜻입니다. ‘응답 미확인’은 응답 없는 BLE 쓰기를 사용했다는 뜻입니다. 수동 조작, 취소, 시간 초과 후에는 실제 조명을 확인하세요.
- 이 버전은 앱을 열어 직접 조작하는 용도입니다. 예약, 원격 서버, 링커, 위젯은 포함하지 않습니다.

### 연결 문제 해결

- 기기가 보이지 않으면 iPhone의 Bluetooth와 앱 접근 권한, 스위처 전원, 다른 앱이나 PC의 연결 여부를 확인하고 다시 검색합니다.
- 저장한 기기에 계속 연결되지 않으면 톱니바퀴 → **기기 등록 해제** 후 다시 검색합니다. iOS가 제공하는 기기 UUID를 사용하므로 MAC 주소를 입력할 필요가 없습니다.
- 다른 동작은 정상이고 물리적으로 두 번째 스위치의 켜기만 실패하면 **기기 호환성**에서 대체 명령을 선택해 볼 수 있습니다. 이 명령은 Android 구현에서 사용한 값으로 실물 기기에서 별도 확인이 필요합니다. 의도와 다르게 동작하면 기본값으로 돌립니다.

## 구현 근거

[클리앙 원문](https://www.clien.net/service/board/lecture/19119993)의 로컬 연결 방식과 [Android 코드](https://github.com/david419kr/io-switcher-local/blob/master/android/flutter_app/lib/main.dart)의 검색 방식 및 BLE 식별자를 참고했습니다. [서버 V2](https://github.com/schiiiele/io-switcher-local-ios/blob/main/switcher_server.py)는 2구에서 두 번째 스위치만 제어합니다. 두 스위치를 모두 지원했던 [v1.0.1의 명령표](https://github.com/schiiiele/io-switcher-local-ios/blob/v1.0.1/switcher/ble.py)를 기본값으로 사용합니다.

| 물리 구동부 | 켜기 | 끄기 |
| --- | --- | --- |
| 1 | `00` | `01` |
| 2 | `02` (선택 시 `05`) | `03` |

[Core Bluetooth](https://developer.apple.com/library/archive/documentation/NetworkingInternetWeb/Conceptual/CoreBluetooth_concepts/PerformingCommonCentralRoleTasks/PerformingCommonCentralRoleTasks.html)로 서비스 `150B`의 특성 `15BA`에 1바이트를 씁니다. 배터리 조회는 `15AA`의 첫 바이트를 읽습니다. 권한을 요청하는 시점은 첫 검색 또는 등록한 기기와의 첫 통신입니다.

## 검증

Xcode에서 iPhone 시뮬레이터를 선택하고 **⌘U**로 단위 테스트와 체험 화면 테스트를 실행할 수 있습니다. 시뮬레이터와 테스트용 가상 통신으로는 실제 BLE 연결, 모터 방향과 배터리 값을 검증할 수 없습니다. 이 부분은 위의 첫 연결 절차로 실물 기기에서 확인하세요.
