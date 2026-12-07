import TacitCore
import Foundation

/// DeepSeek list prices in USD per million tokens, from api-docs.deepseek.com/quick_start/pricing
/// (checked 07-12-2026). Off-peak is half price; peak is 01:00-04:00 and 06:00-10:00 UTC on weekdays.
/// Chinese public holidays also count as off-peak, which this ignores, so costs can read slightly high.
public enum DeepSeekPricing {
    public struct Rates: Sendable, Equatable {
        public let cacheHit: Double
        public let cacheMiss: Double
        public let output: Double
    }

    public static func peakRates(for model: DeepSeekModel) -> Rates {
        switch model {
        case .flash: Rates(cacheHit: 0.006, cacheMiss: 0.30, output: 1.20)
        case .v4Pro: Rates(cacheHit: 0.044, cacheMiss: 1.32, output: 3.96)
        }
    }

    public static func isPeak(_ date: Date) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let weekday = calendar.component(.weekday, from: date) // 1 = Sunday
        guard (2...6).contains(weekday) else { return false }
        let hour = calendar.component(.hour, from: date)
        return (1..<4).contains(hour) || (6..<10).contains(hour)
    }

    public static func cost(of usage: LLMUsage, model: DeepSeekModel, at date: Date = .now) -> Double {
        let rates = peakRates(for: model)
        let hit = min(usage.cachedInputTokens, usage.inputTokens)
        let miss = usage.inputTokens - hit
        let peak = Double(hit) * rates.cacheHit + Double(miss) * rates.cacheMiss + Double(usage.outputTokens) * rates.output
        return peak / 1_000_000 * (isPeak(date) ? 1 : 0.5)
    }
}
