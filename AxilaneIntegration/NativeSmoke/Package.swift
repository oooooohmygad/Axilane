// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AxilaneNativeSmoke",
    platforms: [.macOS(.v13)],
    dependencies: [.package(path: "../NinebotDash")],
    targets: [
        .executableTarget(name: "NativeSmoke",
            dependencies: [.product(name: "NinebotDashCore", package: "NinebotDash")],
            swiftSettings: [.swiftLanguageMode(.v5), .define("AXILANE_NATIVE_TRANSPORT")])
    ]
)
