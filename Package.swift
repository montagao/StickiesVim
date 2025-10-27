// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "StickiesVim",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(
            name: "Vickies",
            targets: ["StickiesVimApp"]
        )
    ],
    dependencies: [
        .package(path: "Vendor/VimR/NvimView")
    ],
    targets: [
        .executableTarget(
            name: "StickiesVimApp",
            dependencies: [
                .product(name: "NvimView", package: "NvimView")
            ],
            path: "Sources/StickiesVimApp",
            resources: [
                .copy("Resources/Neovim")
            ]
        ),
        .testTarget(
            name: "StickiesVimAppTests",
            dependencies: ["StickiesVimApp"],
            path: "Tests/StickiesVimAppTests"
        )
    ]
)
