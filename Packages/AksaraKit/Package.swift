// swift-tools-version: 6.2
import PackageDescription
let package = Package(
    name: "AksaraKit",
    platforms: [.macOS(.v15), .tvOS(.v18), .iOS(.v18)],
    products: [.library(name: "AksaraKit", targets: ["AksaraKit"]),
               .executable(name: "AksaraReplay", targets: ["AksaraReplay"])],
    targets: [.target(name: "AksaraKit"),
              .executableTarget(name: "AksaraReplay", dependencies: ["AksaraKit"]),
              .testTarget(name: "AksaraKitTests", dependencies: ["AksaraKit"])]
)
