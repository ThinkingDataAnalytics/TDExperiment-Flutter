// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "td_experiment",
    platforms: [.iOS(.v12)],
    products: [.library(name: "td-experiment", targets: ["td_experiment"])],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework"),
        .package(url: "https://github.com/ThinkingDataAnalytics/tdexperiment-ios.git", exact: "1.0.3")
    ],
    targets: [
        .target(
            name: "td_experiment",
            dependencies: [
                .product(name: "FlutterFramework", package: "FlutterFramework"),
                .product(name: "TDExperiment", package: "tdexperiment-ios")
            ]
        )
    ]
)
