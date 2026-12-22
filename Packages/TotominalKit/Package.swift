// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "TotominalKit",
    platforms: [.iOS(.v26), .macOS(.v15)],
    products: [
        .library(name: "TotominalKit", targets: ["TotominalKit"]),
        .library(name: "TotominalSSH", targets: ["TotominalSSH"]),
    ],
    dependencies: [
        .package(url: "https://github.com/migueldeicaza/SwiftTerm.git", exact: "1.99.6"),
        .package(url: "https://github.com/apple/swift-nio.git", from: "2.81.0"),
        .package(url: "https://github.com/apple/swift-nio-ssh.git", from: "0.15.5"),
        .package(url: "https://github.com/apple/swift-nio-transport-services.git", from: "1.23.0"),
        .package(url: "https://github.com/apple/swift-crypto.git", "3.0.0"..<"6.0.0"),
    ],
    targets: [
        .target(
            name: "TotominalKit",
            dependencies: [
                .product(name: "SwiftTerm", package: "SwiftTerm"),
                .product(name: "Crypto", package: "swift-crypto"),
            ],
            resources: [.process("Resources")]
        ),
        .target(
            name: "TotominalSSH",
            dependencies: [
                "TotominalKit",
                .product(name: "NIOCore", package: "swift-nio"),
                .product(name: "NIOPosix", package: "swift-nio"),
                .product(name: "NIOSSH", package: "swift-nio-ssh"),
                .product(name: "NIOTransportServices", package: "swift-nio-transport-services",
                         condition: .when(platforms: [.iOS, .macOS])),
                .product(name: "Crypto", package: "swift-crypto"),
            ]
        ),
        .testTarget(
            name: "TotominalKitTests",
            dependencies: [
                "TotominalKit",
                .product(name: "SwiftTerm", package: "SwiftTerm"),
                .product(name: "Crypto", package: "swift-crypto"),
            ]
        ),
        .testTarget(
            name: "TotominalSSHTests",
            dependencies: [
                "TotominalKit",
                "TotominalSSH",
                .product(name: "SwiftTerm", package: "SwiftTerm"),
                .product(name: "Crypto", package: "swift-crypto"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
