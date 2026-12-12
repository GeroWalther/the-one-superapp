import Foundation
import HealthKit

/// TheONE LONGEVITY reads the member's own health data from Apple Health, only
/// with their permission and only to read. Single measurements stay on the
/// iPhone; TheONE receives 7 and 30 day averages.
@MainActor
final class HealthData {
    static let shared = HealthData()
    private let store = HKHealthStore()

    enum Metric: String, CaseIterable, Identifiable, Sendable {
        case steps, sleepHours, restingHeartRate, hrv, vo2max, activeEnergy, weight
        var id: String { rawValue }
    }

    struct Day: Identifiable, Hashable, Sendable {
        let date: Date
        let value: Double
        var id: Date { date }
    }

    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    private var readTypes: Set<HKObjectType> {
        var types: Set<HKObjectType> = [HKCategoryType(.sleepAnalysis)]
        for id: HKQuantityTypeIdentifier in [.stepCount, .restingHeartRate, .heartRateVariabilitySDNN, .vo2Max, .activeEnergyBurned, .bodyMass] {
            types.insert(HKQuantityType(id))
        }
        return types
    }

    /// Asks once; iOS shows its own sheet where the member chooses each type.
    func connect() async -> Bool {
        guard Self.isAvailable else { return false }
        do {
            try await store.requestAuthorization(toShare: [], read: readTypes)
            return true
        } catch {
            return false
        }
    }

    /// The last `days` days for every metric, oldest first; days without data are left out.
    func load(days: Int = 30) async -> [Metric: [Day]] {
        var result: [Metric: [Day]] = [:]
        let calendar = Calendar.current
        let end = calendar.startOfDay(for: .now).addingTimeInterval(86_400)
        let start = end.addingTimeInterval(-Double(days) * 86_400)

        func daily(_ id: HKQuantityTypeIdentifier, unit: HKUnit, sum: Bool) async -> [Day] {
            let type = HKQuantityType(id)
            let predicate = HKQuery.predicateForSamples(withStart: start, end: end)
            let descriptor = HKStatisticsCollectionQueryDescriptor(
                predicate: HKSamplePredicate.quantitySample(type: type, predicate: predicate),
                options: sum ? .cumulativeSum : .discreteAverage,
                anchorDate: start,
                intervalComponents: DateComponents(day: 1)
            )
            guard let collection = try? await descriptor.result(for: store) else { return [] }
            var out: [Day] = []
            collection.enumerateStatistics(from: start, to: end) { stats, _ in
                let quantity = sum ? stats.sumQuantity() : stats.averageQuantity()
                if let quantity { out.append(Day(date: stats.startDate, value: quantity.doubleValue(for: unit))) }
            }
            return out
        }

        result[.steps] = await daily(.stepCount, unit: .count(), sum: true)
        result[.activeEnergy] = await daily(.activeEnergyBurned, unit: .kilocalorie(), sum: true)
        result[.restingHeartRate] = await daily(.restingHeartRate, unit: .count().unitDivided(by: .minute()), sum: false)
        result[.hrv] = await daily(.heartRateVariabilitySDNN, unit: .secondUnit(with: .milli), sum: false)
        result[.vo2max] = await daily(.vo2Max, unit: HKUnit(from: "ml/kg*min"), sum: false)
        result[.weight] = await daily(.bodyMass, unit: .gramUnit(with: .kilo), sum: false)
        result[.sleepHours] = await sleep(from: start, to: end)
        return result
    }

    /// Hours asleep per night, counted on the morning the member woke up.
    private func sleep(from start: Date, to end: Date) async -> [Day] {
        let asleep = HKCategoryValueSleepAnalysis.allAsleepValues.map(\.rawValue)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: HKQuery.predicateForSamples(withStart: start.addingTimeInterval(-43_200), end: end))],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        guard let samples = try? await descriptor.result(for: store) else { return [] }
        let calendar = Calendar.current
        var byDay: [Date: Double] = [:]
        // Several sources (iPhone, Watch, a ring) may record the same night:
        // the source with the most sleep that night counts, never the sum.
        var bySource: [Date: [String: Double]] = [:]
        for sample in samples where asleep.contains(sample.value) {
            let day = calendar.startOfDay(for: sample.endDate)
            let hours = sample.endDate.timeIntervalSince(sample.startDate) / 3600
            bySource[day, default: [:]][sample.sourceRevision.source.bundleIdentifier, default: 0] += hours
        }
        for (day, sources) in bySource { byDay[day] = sources.values.max() ?? 0 }
        return byDay.filter { $0.key >= start }.map { Day(date: $0.key, value: $0.value) }.sorted { $0.date < $1.date }
    }

    /// What TheONE receives: averages only.
    static func summary(_ data: [Metric: [Day]]) -> [String: Any] {
        var metrics: [String: Any] = [:]
        let weekAgo = Date.now.addingTimeInterval(-7 * 86_400)
        for (metric, days) in data where !days.isEmpty {
            let week = days.filter { $0.date >= weekAgo }.map(\.value)
            let all = days.map(\.value)
            var entry: [String: Any] = ["latest": days.last!.value]
            if !week.isEmpty { entry["avg7"] = week.reduce(0, +) / Double(week.count) }
            entry["avg30"] = all.reduce(0, +) / Double(all.count)
            metrics[metric.rawValue] = entry
        }
        return metrics
    }
}
