import ActivityKit
import SwiftUI
import WidgetKit

@main
struct SyncProgressWidget: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: SyncActivityAttributes.self) { context in
      VStack(alignment: .leading, spacing: 8) {
        Label(context.state.title, systemImage: "arrow.triangle.2.circlepath")
          .font(.headline)
        Text(context.isStale ? "等待同步进度更新" : context.state.detail)
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .lineLimit(2)
        SyncProgressBar(percent: context.state.percent)
      }
      .padding()
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Label(context.state.title, systemImage: "arrow.triangle.2.circlepath")
            .font(.headline)
        }
        DynamicIslandExpandedRegion(.bottom) {
          VStack(alignment: .leading, spacing: 6) {
            Text(context.isStale ? "等待同步进度更新" : context.state.detail)
              .font(.caption)
            SyncProgressBar(percent: context.state.percent)
          }
        }
      } compactLeading: {
        Image(systemName: "arrow.triangle.2.circlepath")
      } compactTrailing: {
        if let percent = context.state.percent {
          Text("\(percent)%").monospacedDigit()
        } else {
          Text("同步")
        }
      } minimal: {
        Image(systemName: "arrow.triangle.2.circlepath")
      }
    }
  }
}

private struct SyncProgressBar: View {
  let percent: Int?

  var body: some View {
    if let percent {
      ProgressView(value: Double(percent), total: 100)
        .accessibilityLabel("同步进度")
    } else {
      ProgressView().progressViewStyle(.linear)
        .accessibilityLabel("正在同步")
    }
  }
}
