import Foundation
import LoopstersData
import Testing

@Test func ageUnitsAndBoundaries() {
    let now = Date(timeIntervalSince1970: 2_000_000_000)
    for (seconds, expected) in [(-1, "now"), (59, "now"), (60, "1m"), (720, "12m"), (10_800, "3h"),
                                (172_800, "2d"), (10_368_000, "4mo"), (31_536_000, "1y")] {
        #expect(RelativeAgeFormatter.string(from: now.addingTimeInterval(-Double(seconds)), relativeTo: now) == expected)
    }
}
