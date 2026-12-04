import Foundation

public enum RelativeAgeFormatter {
    public static func string(from date: Date, relativeTo now: Date = .now) -> String {
        let seconds = now.timeIntervalSince(date)
        for (duration, suffix) in [(31_536_000, "y"), (2_592_000, "mo"), (86_400, "d"), (3_600, "h"), (60, "m")] {
            if seconds >= Double(duration) { return "\(Int(seconds / Double(duration)))\(suffix)" }
        }
        return "now"
    }
}
