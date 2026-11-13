import ActivityKit
import Flutter
import Foundation

@available(iOS 16.1, *)
private final class ScheduleLiveActivityManager {
  private static var activity: Activity<ScheduleActivityAttributes>?

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "njust_schedule/live_activity",
      binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "update":
        guard let payload = call.arguments as? [String: Any],
              let state = contentState(payload) else {
          result(nil)
          return
        }
        update(state: state, staleDate: date(from: payload["staleMillis"]))
        result(nil)
      case "end":
        end()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private static func update(state: ScheduleActivityAttributes.ContentState, staleDate: Date?) {
    guard ActivityAuthorizationInfo().areActivitiesEnabled else {
      end()
      return
    }
    let content = ActivityContent(state: state, staleDate: staleDate)
    Task {
      if let current = activity ?? Activity<ScheduleActivityAttributes>.activities.first {
        activity = current
        await current.update(content)
      } else {
        do {
          activity = try Activity.request(
            attributes: ScheduleActivityAttributes(startedAt: .now),
            content: content,
            pushType: nil
          )
        } catch {
          activity = nil
        }
      }
    }
  }

  private static func end() {
    Task {
      let activities = Activity<ScheduleActivityAttributes>.activities
      for item in activities {
        await item.end(nil, dismissalPolicy: .immediate)
      }
      activity = nil
    }
  }

  private static func contentState(
    _ payload: [String: Any]
  ) -> ScheduleActivityAttributes.ContentState? {
    guard let title = payload["title"] as? String,
          let startDate = date(from: payload["startMillis"]),
          let endDate = date(from: payload["endMillis"]) else {
      return nil
    }
    return ScheduleActivityAttributes.ContentState(
      phase: payload["state"] as? String ?? "active",
      title: title,
      location: payload["location"] as? String ?? "",
      teacher: payload["teacher"] as? String ?? "",
      startClock: payload["start"] as? String ?? "",
      endClock: payload["end"] as? String ?? "",
      startDate: startDate,
      endDate: endDate,
      nextTitle: payload["nextTitle"] as? String ?? "",
      nextStart: payload["nextStart"] as? String ?? "",
      nextLocation: payload["nextLocation"] as? String ?? ""
    )
  }

  private static func date(from raw: Any?) -> Date? {
    let milliseconds: Int64?
    if let value = raw as? NSNumber {
      milliseconds = value.int64Value
    } else if let value = raw as? Int64 {
      milliseconds = value
    } else if let value = raw as? Int {
      milliseconds = Int64(value)
    } else {
      milliseconds = nil
    }
    guard let milliseconds else { return nil }
    return Date(timeIntervalSince1970: Double(milliseconds) / 1_000)
  }
}

enum ScheduleLiveActivityBridge {
  static func register(with registrar: FlutterPluginRegistrar) {
    if #available(iOS 16.1, *) {
      ScheduleLiveActivityManager.register(with: registrar)
    }
  }
}
