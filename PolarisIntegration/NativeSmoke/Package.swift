// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PolarisNativeSmoke",
    platforms: [.macOS(.v13)],
    dependencies: [.package(path: "../NinebotDash")],
    targets: [
        .executableTarget(name: "NativeSmoke",
            dependencies: [.product(name: "NinebotDashCore", package: "NinebotDash")],
            swiftSettings: [.swiftLanguageMode(.v5), .define("POLARIS_NATIVE_TRANSPORT")])
    ]
)
