import Foundation

struct ActivityStats: Sendable {
    let totalDuration: TimeInterval
    let categoryStats: [DayCategoryStat]
    let topApps: [DayAppStat]

    init(_ cards: [TimelineCard]) {
        // The newest active block owns each interval. Resume older blocks when it ends.
        let sorted = cards.sorted {
            $0.startTime == $1.startTime ? $0.id.uuidString < $1.id.uuidString : $0.startTime < $1.startTime
        }
        let edges = Set(sorted.flatMap { [$0.startTime, $0.endTime] }).sorted()
        var stack = [Int]()
        var next = 0
        var durations = [Int: TimeInterval]()
        for (start, end) in zip(edges, edges.dropFirst()) {
            while next < sorted.count && sorted[next].startTime <= start {
                stack.append(next)
                next += 1
            }
            while let i = stack.last, sorted[i].endTime <= start { stack.removeLast() }
            if let i = stack.last { durations[i, default: 0] += end.timeIntervalSince(start) }
        }
        let effective = durations.map { (sorted[$0.key], $0.value) }
        totalDuration = durations.values.reduce(0, +)
        // 1. Calculate Category Distribution
        var categoryDurations: [ActivityCategory: TimeInterval] = [:]
        for (card, seconds) in effective {
            categoryDurations[card.category, default: 0] += seconds
        }

        let totalTime = max(1.0, self.totalDuration)
        self.categoryStats = categoryDurations.map { cat, dur in
            DayCategoryStat(
                category: cat,
                duration: dur,
                percentage: (dur / totalTime) * 100.0
            )
        }.sorted { $0.duration > $1.duration }

        // 2. Calculate Top App Usages
        var appDurations: [String: (appName: String, bundleId: String, duration: TimeInterval)] = [:]
        for (card, seconds) in effective {
            for usage in card.appUsages {
                let key = usage.bundleId.isEmpty ? usage.appName : usage.bundleId
                if var existing = appDurations[key] {
                    existing.duration += usage.durationSeconds * seconds / card.duration
                    appDurations[key] = existing
                } else {
                    appDurations[key] = (usage.appName, usage.bundleId, usage.durationSeconds * seconds / card.duration)
                }
            }
        }

        let totalAppTime = max(1.0, appDurations.values.reduce(0.0) { $0 + $1.duration })
        self.topApps = appDurations.values.map { item in
            DayAppStat(
                appName: item.appName,
                bundleId: item.bundleId,
                duration: item.duration,
                percentage: (item.duration / totalAppTime) * 100.0
            )
        }.sorted { $0.duration > $1.duration }

    }
}
