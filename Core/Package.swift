// swift-tools-version: 5.9
// The rules of AMS Inventory: what a thing, a room and a paper are, value today, what needs looking after,
// claim-ready, reading labels and receipts, the move from AMS Packing and how two copies of the file become one.
// No screens here, so `swift test --package-path Core` runs anywhere in seconds.
// 🚨 Nothing real ever lives in this repository: every example, test and picture uses invented values.
import PackageDescription

let package = Package(
    name: "InventoryCore",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [.library(name: "InventoryCore", targets: ["InventoryCore"])],
    targets: [
        .target(name: "InventoryCore"),
        .testTarget(name: "InventoryCoreTests", dependencies: ["InventoryCore"]),
    ]
)
