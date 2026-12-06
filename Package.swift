// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AppsterdamEventsHistory",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "generate-history", targets: ["GenerateHistory"]),
        .executable(name: "generate-calendar", targets: ["GenerateCalendar"])
    ],
    targets: [
        .target(name: "EventData"),
        .executableTarget(name: "GenerateHistory", dependencies: ["EventData"]),
        .executableTarget(name: "GenerateCalendar", dependencies: ["EventData"])
    ]
)
