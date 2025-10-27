// swift-tools-version: 6.0

import PackageDescription

let package = Package(
  name: "Commons",
  platforms: [.macOS(.v13)],
  products: [
    .library(name: "Commons", targets: ["Commons", "CommonsObjC"]),
  ],
  dependencies: [],
  targets: [
    .target(
      name: "Commons",
      dependencies: []
    ),
    .target(name: "CommonsObjC", dependencies: []),
  ]
)
