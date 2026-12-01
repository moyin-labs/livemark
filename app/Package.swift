// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "LiveMark",
    platforms: [.macOS(.v13)],
    dependencies: [.package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1")],
    targets: [
        .executableTarget(
            name: "LiveMark",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/LiveMark",
            resources: [
                // .copy 保留文件名与层级: WKWebView loadFileURL 需要稳定的相对路径
                .copy("Resources/WebKernel")
            ],
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
                .linkedFramework("AppKit"),
                .linkedFramework("WebKit"),
            ]
        ),
    ]
)
