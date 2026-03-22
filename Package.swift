// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "SmartScan",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "SmartScanApp", targets: ["SmartScanApp"])
    ],
    targets: [
        .executableTarget(
            name: "SmartScanApp",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Quartz"),
                .linkedFramework("ImageCaptureCore"),
                .linkedFramework("Security"),
                .linkedFramework("Network"),
                .linkedFramework("PDFKit"),
                .linkedFramework("UniformTypeIdentifiers")
            ]
        ),
        .testTarget(
            name: "SmartScanAppTests",
            dependencies: ["SmartScanApp"]
        )
    ]
)
