// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "WebPKern",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [
        .library(name: "WebPKern", targets: ["WebPKern"])
    ],
    dependencies: [
        .package(url: "https://github.com/SDWebImage/libwebp-Xcode.git", from: "1.5.0")
    ],
    targets: [
        .target(
            name: "WebPKern",
            dependencies: [.product(name: "libwebp", package: "libwebp-Xcode")]
        )
    ]
)
