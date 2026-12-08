import SwiftUI

/// Presentation only; battery and range calculations remain in BatterySheet.
enum AppleProBatteryStyle {
    static func metricColor(charging: Bool) -> Color {
        charging ? AppleProColors.charge : AppleProColors.action
    }

    static func barGradient(charging: Bool) -> LinearGradient {
        let color = metricColor(charging: charging)
        return LinearGradient(colors: [color.opacity(0.72), color], startPoint: .leading, endPoint: .trailing)
    }
}
