// swift-tools-version: 6.0
import PackageDescription

// Harness for the app's pure logic: protocol encoding, screen geometry, device
// addressing, and label parsing. Bitrig's project generator does not build test
// bundles, so these sources are symlinked in here and exercised with `swift test`
// from this directory. The files are the same ones the app target compiles.
let package = Package(
  name: "JetKVMCore",
  platforms: [.macOS(.v14)],
  targets: [
    .target(name: "JetKVMCore", path: "Core"),
    .testTarget(name: "JetKVMCoreTests", dependencies: ["JetKVMCore"], path: "CoreTests")
  ]
)
