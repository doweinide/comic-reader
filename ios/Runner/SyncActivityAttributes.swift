import ActivityKit

@available(iOS 16.2, *)
struct SyncActivityAttributes: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    let title: String
    let detail: String
    let percent: Int?
  }
}
