import Foundation
@testable import LoopstersDesign
import LoopstersDomain
import Testing

@Test func readingSizeDeltasIncreaseMonotonically() {
    let deltas = ReadingTextSize.allCases.map(\.delta)
    #expect(deltas == [-2, 0, 2, 4])
}

@Test(arguments: [
    (ReadingTextSize.compact, 17.0, 15.3),
    (.standard, 19.0, 17.1),
    (.large, 21.0, 18.9),
    (.extraLarge, 23.0, 20.7)
])
func feedTitleSize(_ size: ReadingTextSize, serifPoints: Double, systemPoints: Double) {
    let serif = LoopstersTheme(fontFamily: .serif, textSize: size)
    let system = LoopstersTheme(fontFamily: .system, textSize: size)
    #expect(serif.effectiveBodySize(for: 19) == CGFloat(serifPoints))
    #expect(abs(system.effectiveBodySize(for: 19) - CGFloat(systemPoints)) < 0.001)
}

@Test func compactFloorAppliesToSmallBodyAndMonoSizes() {
    let serif = LoopstersTheme(fontFamily: .serif, textSize: .compact)
    let system = LoopstersTheme(fontFamily: .system, textSize: .compact)

    #expect(serif.effectiveBodySize(for: 17) == 15)
    #expect(abs(system.effectiveBodySize(for: 17) - 13.5) < 0.001)

    // Base 14 metadata stays 12pt in Serif Compact, while System (12 * 0.90 = 10.8) clamps to 11pt.
    #expect(serif.effectiveBodySize(for: 14) == 12)
    #expect(system.effectiveBodySize(for: 14) == 11)

    // Small mono labels (11pt OP badge, 12.5pt code) clamp cleanly at 11pt in Compact.
    #expect(serif.effectiveMonoSize(for: 11) == 11)
    #expect(system.effectiveMonoSize(for: 11) == 11)
    #expect(serif.effectiveMonoSize(for: 12.5) == 11)
    #expect(system.effectiveMonoSize(for: 12.5) == 11)
}

@Test(arguments: ReadingTextSize.allCases)
func monoSizeUsesTheSameBundledFaceInBothFamilies(_ size: ReadingTextSize) {
    let serif = LoopstersTheme(fontFamily: .serif, textSize: size)
    let system = LoopstersTheme(fontFamily: .system, textSize: size)
    #expect(serif.effectiveMonoSize(for: 14) == max(11, 14 + CGFloat(size.delta)))
    #expect(system.effectiveMonoSize(for: 14) == serif.effectiveMonoSize(for: 14))
}

@Test func displaySizeAppliesOpticalScaleInSystemAndFloorInSerif() {
    let serifCompact = LoopstersTheme(fontFamily: .serif, textSize: .compact)
    let systemCompact = LoopstersTheme(fontFamily: .system, textSize: .compact)
    #expect(serifCompact.effectiveDisplaySize(for: 22) == 20)
    #expect(abs(systemCompact.effectiveDisplaySize(for: 22) - 18.0) < 0.001)
    #expect(serifCompact.effectiveDisplaySize(for: 11) == 11)
}
