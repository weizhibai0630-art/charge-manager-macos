// swift-tools-version: 6.2
import PackageDescription

var products: [Product] = [.library(name: "ChargeCore", targets: ["ChargeCore"])]
var targets: [Target] = [
    .target(name: "ChargeCore"),
    .testTarget(name: "ChargeCoreTests", dependencies: ["ChargeCore"]),
]

#if os(macOS)
products.append(.executable(name: "ChargeManager", targets: ["ChargeManager"]))
targets.append(.executableTarget(name: "ChargeManager", dependencies: ["ChargeCore"]))
#endif

let package = Package(
    name: "ChargeManager",
    platforms: [.macOS(.v26)],
    products: products,
    targets: targets
)
