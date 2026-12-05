// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "EasyIPMac",
    platforms: [.macOS(.v12)],
    targets: [
        // Protocole Panasonic, interfaces réseau, sockets : sans interface graphique, testable.
        .target(name: "EasyIPCore"),
        // Application SwiftUI.
        .executableTarget(name: "EasyIPMac", dependencies: ["EasyIPCore"]),
        .testTarget(name: "EasyIPCoreTests", dependencies: ["EasyIPCore"]),
    ]
)
