// swift-tools-version: 6.2

import PackageDescription

// What is written by hand is held to the strictest the compiler offers: the
// checks of Swift 6 for data races, and every warning an error.
let strict: [SwiftSetting] = [
  .swiftLanguageMode(.v6),
  .treatAllWarnings(as: .error),
]

let package = Package(
  name: "Mac",
  platforms: [.macOS(.v26)],
  targets: [
    // The frontend for macOS. Everything in it is user interface; the rest
    // is in the core.
    .target(name: "Frontend", dependencies: ["Core"], swiftSettings: strict),
    .executableTarget(name: "App", dependencies: ["Frontend"], swiftSettings: strict),
    .testTarget(name: "FrontendTests", dependencies: ["Frontend"], swiftSettings: strict),

    // The core, as build.sh puts it into Generated/ from the Rust side: the
    // Swift module that UniFFI writes, the C declarations below it, and the
    // compiled library itself. None of it is kept in the repo.
    .target(
      name: "Core",
      dependencies: ["CoreFFI"],
      path: "Generated/Core",
      linkerSettings: [
        .unsafeFlags(["-L\(Context.packageDirectory)/Generated/lib"]),
        .linkedLibrary("editor_bridge"),
      ]
    ),
    .systemLibrary(name: "CoreFFI", path: "Generated/CoreFFI"),
  ]
)
