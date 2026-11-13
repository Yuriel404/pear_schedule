import ActivityKit
import SwiftUI
import WidgetKit

@main
struct ScheduleWidgetBundle: WidgetBundle {
  var body: some Widget {
    ScheduleLiveActivityWidget()
  }
}

struct ScheduleLiveActivityWidget: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: ScheduleActivityAttributes.self) { context in
      LockScreenScheduleView(state: context.state)
        .activityBackgroundTint(Color(red: 0.19, green: 0.15, blue: 0.30))
        .activitySystemActionForegroundColor(.white)
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Label {
            Text(context.state.startClock)
          } icon: {
            Image(systemName: "clock.fill")
          }
          .font(.caption.bold())
          .foregroundStyle(.secondary)
        }
        DynamicIslandExpandedRegion(.trailing) {
          Text(context.state.endClock)
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
        DynamicIslandExpandedRegion(.center) {
          VStack(alignment: .leading, spacing: 3) {
            Text(context.state.title)
              .font(.headline)
              .lineLimit(2)
            Text(context.state.location)
              .font(.caption)
              .foregroundStyle(.secondary)
              .lineLimit(1)
          }
        }
        DynamicIslandExpandedRegion(.bottom) {
          ProgressView(
            timerInterval: context.state.startDate...context.state.endDate,
            countsDown: false
          )
          .tint(.purple)
        }
      } compactLeading: {
        Image(systemName: "book.closed.fill")
          .foregroundStyle(.purple)
      } compactTrailing: {
        Text(timerInterval: context.state.startDate...context.state.endDate, countsDown: true)
          .monospacedDigit()
          .frame(maxWidth: 48)
      } minimal: {
        Image(systemName: "book.closed.fill")
          .foregroundStyle(.purple)
      }
      .keylineTint(.purple)
    }
  }
}

private struct LockScreenScheduleView: View {
  let state: ScheduleActivityAttributes.ContentState

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Text(state.phase == "upcoming" ? "下一节" : "上课中")
          .font(.caption.bold())
          .foregroundStyle(.purple)
        Spacer()
        Text("\(state.startClock)-\(state.endClock)")
          .font(.caption.monospacedDigit())
          .foregroundStyle(.secondary)
      }
      Text(state.title)
        .font(.title3.bold())
        .lineLimit(2)
      HStack(spacing: 12) {
        Label(state.location, systemImage: "mappin.and.ellipse")
        if !state.teacher.isEmpty {
          Label(state.teacher, systemImage: "person")
        }
      }
      .font(.caption)
      .foregroundStyle(.secondary)
      ProgressView(
        timerInterval: state.startDate...state.endDate,
        countsDown: false
      )
      .tint(.purple)
      if !state.nextTitle.isEmpty {
        Text("下一节 \(state.nextStart) \(state.nextTitle)")
          .font(.caption)
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
    }
    .padding()
  }
}
