import ActivityKit
import SwiftUI
import WidgetKit

struct CastLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CastActivityAttributes.self) { context in
            lockBanner(context.state)
                .padding(.horizontal, 18)
                .padding(.vertical, 16)
                .activityBackgroundTint(Color.black.opacity(0.88))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 3) {
                        Label(context.state.title, systemImage: "airplayvideo")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color(red: 0.35, green: 0.72, blue: 1.0))
                        Text(context.state.detail)
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.5))
                            .lineLimit(1)
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(context.state.sizeText)
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Text(timerInterval: context.state.startedAt...Date.distantFuture, countsDown: false)
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(.white.opacity(0.7))
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                    .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Text(context.state.dashboard ? "画面已送到极核仪表" : "本机预览与触控可用")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.78))
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        Image(systemName: "bolt.car.fill")
                            .foregroundStyle(Color(red: 0.35, green: 0.72, blue: 1.0))
                    }
                    .padding(.horizontal, 4)
                    .padding(.bottom, 2)
                }
            } compactLeading: {
                Image(systemName: "airplayvideo")
                    .foregroundStyle(Color(red: 0.35, green: 0.72, blue: 1.0))
            } compactTrailing: {
                Text("投屏")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(Color(red: 0.35, green: 0.72, blue: 1.0))
            } minimal: {
                Image(systemName: "airplayvideo")
                    .foregroundStyle(Color(red: 0.35, green: 0.72, blue: 1.0))
            }
        }
    }

    private func lockBanner(_ state: CastActivityAttributes.ContentState) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Label(state.title, systemImage: "airplayvideo")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(red: 0.45, green: 0.78, blue: 1.0))
                Spacer(minLength: 8)
                Text(timerInterval: state.startedAt...Date.distantFuture, countsDown: false)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.85))
            }
            HStack {
                Text(state.detail)
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                Text(state.sizeText)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.7))
            }
            Text(state.dashboard ? "画面已送到极核仪表，锁屏也可继续。" : "本机预览与触控可用，锁屏也可继续。")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.55))
        }
        .foregroundStyle(.white)
    }
}
