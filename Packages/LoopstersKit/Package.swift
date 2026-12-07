// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "LoopstersKit",
    platforms: [
        .iOS(.v26),
        .macOS(.v15)
    ],
    products: [
        .library(name: "LoopstersDomain", targets: ["LoopstersDomain"]),
        .library(name: "LoopstersData", targets: ["LoopstersData"]),
        .library(name: "LoopstersDesign", targets: ["LoopstersDesign"])
    ],
    targets: [
        .target(
            name: "LoopstersDomain"
        ),
        .target(
            name: "LoopstersData",
            dependencies: ["LoopstersDomain"]
        ),
        .target(
            name: "LoopstersDesign",
            dependencies: ["LoopstersDomain"]
        ),
        .testTarget(
            name: "LoopstersDataTests",
            dependencies: ["LoopstersData", "LoopstersDomain"]
        ),
        .testTarget(
            name: "LoopstersDesignTests",
            dependencies: ["LoopstersDesign", "LoopstersDomain"]
        )
    ]
)
