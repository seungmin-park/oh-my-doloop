import CoreText
import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// `design/tokens.css`의 값을 같은 이름으로 옮긴 것. 화면과 부품은 여기 값만 쓴다.
enum Theme {
    /// 글자와 누르는 곳은 기기마다 기본 크기가 다르다(본문 Mac 13, iPhone 17).
    static func pick(mac: CGFloat, phone: CGFloat) -> CGFloat {
        #if os(iOS)
        phone
        #else
        mac
        #endif
    }

    // MARK: 색 (라이트, 다크)

    enum Colors {
        // 배경 세 단계
        static let bgWindow = Color(light: 0xF2F1F0, dark: 0x0E0E11)
        static let bgPane = Color(light: 0xFFFFFF, dark: 0x17171B)
        static let bgRaised = Color(light: 0xFFFFFF, dark: 0x26262C)

        // 글자
        static let textPrimary = Color(light: 0x1A1A1F, dark: 0xF3F2F4)
        static let textSecondary = Color(light: 0x55545C, dark: 0xB9B7C0)
        static let textTertiary = Color(light: 0x6B6A73, dark: 0x9F9DA8)

        // 선. strong은 체크박스처럼 알아봐야 하는 조작부 테두리에 쓴다.
        static let border = Color(light: 0xE4E3E6, dark: 0x34343B)
        static let borderStrong = Color(light: 0x85848E, dark: 0x807F8B)

        // 강조색은 하나. 주 버튼, 고른 항목, 오늘 날짜, 포커스에 쓴다.
        static let accent = Color(light: 0xBC4025, dark: 0xFF9A78)
        static let onAccent = Color(light: 0xFFFFFF, dark: 0x3A1408)
        static let accentSoft = Color(light: 0xFBE9E3, dark: 0x46261C)

        // 상태. 신호등과 행 상태가 같은 색을 쓴다. 모양과 함께 표시한다.
        static let statusDone = Color(light: 0x1F7A4D, dark: 0x5CC98F)
        static let statusPartial = Color(light: 0x8F6400, dark: 0xE0B04A)
        static let statusMissed = Color(light: 0xB01E46, dark: 0xFF8098)
        static let statusRest = Color(light: 0x4F6D8F, dark: 0x8FA9C7)
        static let statusSkipped = Color(light: 0x6B6A73, dark: 0x9F9DA8)
        static let onStatus = Color(light: 0xFFFFFF, dark: 0x17171B)

        // 목록·루틴 묶음에 정하는 색. 할 일·습관이 따른다.
        static let label1 = Color(light: 0x0A6A8F, dark: 0x74C7E6)
        static let label2 = Color(light: 0x1F7A4D, dark: 0x5CC98F)
        static let label3 = Color(light: 0x8F6400, dark: 0xE0B04A)
        static let label4 = Color(light: 0xA33F6B, dark: 0xEE8FB8)
        static let label5 = Color(light: 0x5B4CB0, dark: 0xA99BF0)
        static let label6 = Color(light: 0xB04E1F, dark: 0xF09A6A)

        /// 색 번호의 색. 색을 정하지 않은 항목은 무채색이다.
        static func label(_ number: Int?) -> Color {
            switch number {
            case 1: label1
            case 2: label2
            case 3: label3
            case 4: label4
            case 5: label5
            case 6: label6
            default: textTertiary
            }
        }

        static let mapSea = Color(light: 0xDCE8EE, dark: 0x18262E)

        // 지구본 항로와 그 테두리
        static let globeRoute = Color(light: 0xFFFFFF, dark: 0xFFFFFF)
        static let globeCasing = Color(light: 0x25212A, dark: 0x201E24)

        static let overlay = Color(light: 0x25212A, lightOpacity: 0.28, dark: 0x000000, darkOpacity: 0.52)
        static let shadow = Color(light: 0x25212A, lightOpacity: 0.16, dark: 0x000000, darkOpacity: 0.48)
    }

    // MARK: 하늘

    /// 해 고도마다 정해 둔 하늘색. 순서는 `SkyRules.stops`와 같다: 한밤, 박명, 해 질 녘, 노을, 낮은 해, 한낮.
    enum Sky {
        struct Palette {
            let zenith, mid, horizon, sun, cloudLit, cloudShade: UInt32
        }

        static let palettes = [
            Palette(zenith: 0x0A1126, mid: 0x16233F, horizon: 0x33476F, sun: 0x000000, cloudLit: 0x5A6C99, cloudShade: 0x1C2742),
            Palette(zenith: 0x0D1A3A, mid: 0x2A3F6E, horizon: 0xB4766E, sun: 0xE0683C, cloudLit: 0x6C6A8E, cloudShade: 0x1C2544),
            Palette(zenith: 0x1E3566, mid: 0x6A6F9C, horizon: 0xF29A62, sun: 0xFF7A3A, cloudLit: 0xF0A08A, cloudShade: 0x3E4270),
            Palette(zenith: 0x2F5B96, mid: 0x8FA3BE, horizon: 0xFBC98A, sun: 0xFFB060, cloudLit: 0xFFD6AE, cloudShade: 0x66698F),
            Palette(zenith: 0x2C6BB4, mid: 0x78A9D6, horizon: 0xE6E4DA, sun: 0xFFE2B4, cloudLit: 0xFFF4E2, cloudShade: 0x8497B8),
            Palette(zenith: 0x1C5BAE, mid: 0x5C9CDC, horizon: 0xCFE4F2, sun: 0xFFF8EC, cloudLit: 0xFFFFFF, cloudShade: 0x9DB4D2),
        ]

        /// 하늘 위 글자와 그 뒤에 까는 그늘.
        static let ink = Color(light: 0xFFFFFF, dark: 0xFFFFFF)
        static let shade = Color(light: 0x0A0F1C, dark: 0x0A0F1C)
        static let shadeTop = 0.55
        static let shadeBottom = 0.6

        // 탑승권 종이와 글자. 하늘 위에 놓이므로 다크에서도 종이색이다.
        static let paper = Color(light: 0xF6F1E8, dark: 0xF6F1E8)
        static let paperInk = Color(light: 0x21212E, dark: 0x21212E)
        static let paperFaint = Color(light: 0x5F5D68, dark: 0x5F5D68)
    }

    // MARK: 글꼴

    enum Weight {
        case regular, semibold

        var postScriptName: String {
            switch self {
            case .regular: "Pretendard-Regular"
            case .semibold: "Pretendard-SemiBold"
            }
        }
    }

    /// 글자 크기와 줄 높이.
    enum TextStyle {
        case caption, body, rowTitle, popoverTitle, largeTitle, timer, screenTitle, stat, flight, skyTitle

        var size: CGFloat {
            switch self {
            case .caption: Theme.pick(mac: 11, phone: 13)
            case .body: Theme.pick(mac: 13, phone: 17)
            case .rowTitle: Theme.pick(mac: 14, phone: 17)
            case .popoverTitle: Theme.pick(mac: 16, phone: 20)
            case .largeTitle: Theme.pick(mac: 28, phone: 34)
            case .timer: Theme.pick(mac: 48, phone: 64)
            case .screenTitle: Theme.pick(mac: 20, phone: 22)
            case .stat: Theme.pick(mac: 28, phone: 34)
            case .flight: Theme.pick(mac: 88, phone: 104)
            case .skyTitle: 44
            }
        }

        var lineHeight: CGFloat {
            switch self {
            case .caption: Theme.pick(mac: 16, phone: 18)
            case .body: Theme.pick(mac: 20, phone: 24)
            case .rowTitle: Theme.pick(mac: 20, phone: 24)
            case .popoverTitle: Theme.pick(mac: 24, phone: 26)
            case .largeTitle: Theme.pick(mac: 36, phone: 42)
            case .timer: Theme.pick(mac: 56, phone: 72)
            case .screenTitle: 28
            case .stat: Theme.pick(mac: 36, phone: 42)
            case .flight: Theme.pick(mac: 96, phone: 112)
            case .skyTitle: 52
            }
        }

        /// 글자 크기 설정(Dynamic Type)을 따라 커지는 기준.
        var relative: Font.TextStyle {
            switch self {
            case .caption: .footnote
            case .body: .body
            case .rowTitle: .body
            case .popoverTitle: .headline
            case .largeTitle, .stat: .largeTitle
            case .timer, .flight, .skyTitle: .largeTitle
            case .screenTitle: .title2
            }
        }
    }

    static func font(_ style: TextStyle, _ weight: Weight = .regular) -> Font {
        .custom(weight.postScriptName, size: style.size, relativeTo: style.relative)
    }

    /// 앱 번들의 프리텐다드를 등록한다. 앱이 켜질 때 한 번 부른다.
    static func registerFonts() {
        for (name, type) in [("Pretendard-Regular", "otf"), ("Pretendard-SemiBold", "otf")] {
            guard let url = Bundle.main.url(forResource: name, withExtension: type) else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    // MARK: 간격

    enum Space {
        static let s1: CGFloat = 4
        static let s2: CGFloat = 8
        static let s3: CGFloat = 12
        static let s4: CGFloat = 16
        static let s5: CGFloat = 20
    }

    // MARK: 아이콘

    enum Icon {
        static let row: CGFloat = Theme.pick(mac: 14, phone: 17)
        static let sidebar: CGFloat = 20
        static let button: CGFloat = 24
        static let topbar: CGFloat = 28
    }

    // MARK: 조작부, 행, 창 구조, 작은 표시

    enum Size {
        static let control: CGFloat = Theme.pick(mac: 18, phone: 24)
        static let controlMark: CGFloat = Theme.pick(mac: 9, phone: 12)
        static let widthRestMark: CGFloat = Theme.pick(mac: 8, phone: 10)
        static let chip: CGFloat = Theme.pick(mac: 28, phone: 36)
        static let rowList: CGFloat = Theme.pick(mac: 38, phone: 52)
        static let rowListTwoLine: CGFloat = Theme.pick(mac: 58, phone: 64)
        static let rowSidebar: CGFloat = Theme.pick(mac: 32, phone: 44)
        static let rowCommand: CGFloat = 40

        static let topbar: CGFloat = 48
        static let widthSidebar: CGFloat = 220
        static let widthPopover: CGFloat = 216
        static let widthDetail: CGFloat = 280
        static let tabbar: CGFloat = 56

        static let dot: CGFloat = 6
        static let badge: CGFloat = Theme.pick(mac: 20, phone: 24)
        static let day: CGFloat = Theme.pick(mac: 28, phone: 36)
        static let nowDot: CGFloat = 10
        static let sheetHandle: CGFloat = 36
        static let touch: CGFloat = 44
        static let sheetAdd: CGFloat = 140

        /// 큰 버튼 안 글자의 높이. 버튼 여백을 더해 iPhone에서 50 안팎이 된다.
        static let buttonLabel: CGFloat = Theme.pick(mac: 18, phone: 34)

        static let widthPeriod: CGFloat = Theme.pick(mac: 40, phone: 44)
        static let widthWeek: CGFloat = Theme.pick(mac: 300, phone: 340)
        static let widthSpine: CGFloat = 2
        static let calendarSlot: CGFloat = 16
        static let calendarSlotPhone: CGFloat = 24
        static let widthCalendarGutter: CGFloat = 40
        static let widthCalendarPool: CGFloat = 176

        static let widthForm: CGFloat = 520
        /// 목록을 읽기 좋은 가장 넓은 폭.
        static let widthReading: CGFloat = 680
        static let widthFormLabel: CGFloat = Theme.pick(mac: 80, phone: 96)

        // 비행
        static let heightFlightMap: CGFloat = 300
        static let widthTimeRuler: CGFloat = 64
        static let wheelRow: CGFloat = 32
        static let seat: CGFloat = 36
        static let widthPass: CGFloat = 320
        static let heightBarcode: CGFloat = 36
        static let hold: CGFloat = 56
        /// 하늘 위 유리 버튼 안의 그림 자리.
        static let toolIcon: CGFloat = Theme.pick(mac: 24, phone: 32)
        /// 오늘과 착륙 화면 위쪽의 하늘.
        static let heightSky: CGFloat = Theme.pick(mac: 240, phone: 350)
        static let heightSkyShort: CGFloat = 230
        static let ticketNotch: CGFloat = 11
        static let foil: CGFloat = 14
        static let plane: CGFloat = 28
        static let focusRing: CGFloat = 240
        static let globe: CGFloat = 320
        static let heightCard: CGFloat = 200

        // 통계
        static let heightChart: CGFloat = 160
        static let heightCabinWindow: CGFloat = 32

        // Mac 창 기본 크기(목업 기기 크기와 같다)
        static let macWindowWidth: CGFloat = 1120
        static let macWindowHeight: CGFloat = 760
        static let heightWindowMin: CGFloat = 520
    }

    // MARK: 모서리, 선, 움직임

    enum Radius {
        static let control: CGFloat = Theme.pick(mac: 4, phone: 7)
        static let row: CGFloat = Theme.pick(mac: 6, phone: 12)
        static let raised: CGFloat = Theme.pick(mac: 10, phone: 18)
        /// 하늘 위로 올라오는 판.
        static let sheet: CGFloat = 30
        static let full: CGFloat = 999
    }

    enum Line {
        static let border: CGFloat = 1
        static let focusRing: CGFloat = 2
    }

    enum Shadow {
        static let raisedRadius: CGFloat = 16
        static let raisedY: CGFloat = 4
    }

    enum Motion {
        static let fast: Double = 0.12
        static let tear: Double = 0.6
        /// 하늘만 남기고 버튼을 숨기기까지.
        static let hideTools: Double = 8
    }
}

extension Color {
    /// 라이트·다크 두 값을 가진 색. 시스템 모양을 따라 바뀐다.
    init(light: UInt32, lightOpacity: Double = 1, dark: UInt32, darkOpacity: Double = 1) {
        #if canImport(UIKit)
        self.init(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(rgb: dark, alpha: darkOpacity)
                : UIColor(rgb: light, alpha: lightOpacity)
        })
        #else
        self.init(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(rgb: dark, alpha: darkOpacity)
                : NSColor(rgb: light, alpha: lightOpacity)
        })
        #endif
    }
}

#if canImport(UIKit)
private extension UIColor {
    convenience init(rgb: UInt32, alpha: Double) {
        self.init(
            red: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: alpha
        )
    }
}
#else
private extension NSColor {
    convenience init(rgb: UInt32, alpha: Double) {
        self.init(
            srgbRed: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: alpha
        )
    }
}
#endif
