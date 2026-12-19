// swift-tools-version: 6.3

import PackageDescription
import Foundation

/// The sibling checkouts (`../NucleantUI`, `../PySpirv`) under
/// `NUCLEANT_LOCAL_DEV=1`, as every Nucleant package reads it; their
/// releases on GitHub otherwise.
let localDev = ["1", "true", "yes"].contains(
    (ProcessInfo.processInfo.environment["NUCLEANT_LOCAL_DEV"] ?? "").lowercased()
)

func nucleantDependencies() -> [Package.Dependency] {
    if localDev {
        return ["NucleantUI", "PySpirv"].map { .package(path: "../\($0)") }
    }
    return [
        .package(url: "https://github.com/NucleantUI/NucleantUI.git", .upToNextMinor(from: "0.3.0")),
        .package(url: "https://github.com/NucleantUI/PySpirv.git", .upToNextMinor(from: "0.0.1")),
    ]
}

let package = Package(
    name: "NucleantUI_PySpirv",
    platforms: [
        .macOS(.v14),
        .iOS(.v17),
    ],
    products: [
        .library(name: "NucleantUI_PySpirv", targets: ["NucleantUI_PySpirv"]),
    ],
    dependencies: nucleantDependencies(),
    targets: [
        // PySpirv source compiled at run time into a NucleantUI
        // `ShaderProtocol`. NucleantUI itself knows only SPIR-V.
        .target(
            name: "NucleantUI_PySpirv",
            dependencies: [
                .product(name: "NucleantUI", package: "NucleantUI"),
                .product(name: "PySpirv", package: "PySpirv"),
            ]
        ),
        .testTarget(
            name: "NucleantUI_PySpirvTests",
            dependencies: ["NucleantUI_PySpirv"]
        ),
    ]
)
