// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LinPlayer",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "CoreModels", targets: ["CoreModels"]),
        .library(name: "PlaybackKit", targets: ["PlaybackKit"]),
        .library(name: "ServerKit", targets: ["ServerKit"]),
        .library(name: "FileAccessKit", targets: ["FileAccessKit"]),
        .library(name: "MediaLibrary", targets: ["MediaLibrary"]),
        .library(name: "PersistenceKit", targets: ["PersistenceKit"]),
        .library(name: "PlayerUI", targets: ["PlayerUI"]),
    ],
    dependencies: [
        // Vendored KSPlayer 2.3.4 + 杜比视界补丁（VT 按 DV 建解码会话，修 P5 色偏）；上游无此修复，本地维护。
        .package(path: "Vendor/KSPlayer"),
        // 取消注释以接入其余外部依赖；相关代码用 #if canImport(...) 守卫，加依赖即激活。
        // .package(url: "https://github.com/amosavian/AMSMB2.git", from: "3.0.0"),
        // .package(url: "https://github.com/SDWebImage/SDWebImageSwiftUI.git", from: "3.0.0"),
    ],
    targets: [
        .target(name: "CoreModels"),

        .target(
            name: "PlaybackKit",
            dependencies: [
                "CoreModels",
                .product(name: "KSPlayer", package: "KSPlayer"),
            ]
        ),
        .target(name: "ServerKit", dependencies: ["CoreModels"]),
        .target(
            name: "FileAccessKit",
            dependencies: [
                "CoreModels",
                // .product(name: "AMSMB2", package: "AMSMB2"),
            ]
        ),
        .target(name: "MediaLibrary", dependencies: ["CoreModels", "FileAccessKit"]),
        .target(name: "PersistenceKit", dependencies: ["CoreModels"]),
        .target(
            name: "PlayerUI",
            dependencies: [
                "CoreModels",
                "PlaybackKit",
                // .product(name: "SDWebImageSwiftUI", package: "SDWebImageSwiftUI"),
            ]
        ),

        .testTarget(name: "LinPlayerTests", dependencies: ["CoreModels", "ServerKit"]),
    ],
    swiftLanguageModes: [.v5]
)
