// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "SpeedX",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "SpeedX",
            path: "Sources/SpeedX",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("CoreWLAN"),
                .linkedFramework("Network"),
                .linkedFramework("UserNotifications"),
            ]
        )
    ]
)
