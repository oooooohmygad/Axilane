import SwiftUI

/// 车辆页加载 / 空态（从 VehicleView 拆出）。
enum VehicleHomeStates {
    static func loading() -> some View {
        VStack(spacing: 12) {
            SkeletonBar(height: 360, radius: 0)
            HStack(spacing: 9) {
                SkeletonBar(height: 198, radius: 16)
                SkeletonBar(height: 198, radius: 16)
            }
            .padding(.horizontal, 16)
            SkeletonBar(height: 88, radius: 16)
                .padding(.horizontal, 16)
        }
        .padding(.top, ScreenMetrics.statusBarHeight)
    }

    static func empty(message: String, onRetry: @escaping () -> Void) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "bolt.car")
                .font(.system(size: 34, weight: .regular))
                .foregroundStyle(Theme.tertiary)
            Text(message)
                .font(Theme.headline)
                .foregroundStyle(Theme.label)
                .multilineTextAlignment(.center)
            Button(action: onRetry) {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12, weight: .semibold))
                    Text("重新加载")
                        .font(.system(size: 14, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .background(Capsule().fill(Theme.brand))
            }
            .buttonStyle(PressableStyle(scale: 0.95, brightness: 0))
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, ScreenMetrics.statusBarHeight + 120)
    }
}
