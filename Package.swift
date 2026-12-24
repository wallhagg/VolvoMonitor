// swift-tools-version: 5.10
import PackageDescription
let package = Package(name: "MonitorCore", platforms: [.macOS(.v14), .iOS("26.0")], targets: [
    .target(name: "MonitorCore", path: "Core"),
    .testTarget(name: "MonitorTests", dependencies: ["MonitorCore"], path: "Tests")
])
