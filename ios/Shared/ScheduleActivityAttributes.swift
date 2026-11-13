import ActivityKit
import Foundation

@available(iOS 16.1, *)
struct ScheduleActivityAttributes: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    var phase: String
    var title: String
    var location: String
    var teacher: String
    var startClock: String
    var endClock: String
    var startDate: Date
    var endDate: Date
    var nextTitle: String
    var nextStart: String
    var nextLocation: String
  }

  var startedAt: Date
}
