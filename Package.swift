// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Folio",
    platforms: [.iOS(.v15), .macOS(.v12)],
    products: [.library(name: "Folio", targets: ["Folio", "FolioObjC"])],
    targets: [

        .target(name: "FolioObjC", publicHeadersPath: "include"),
        .target(name: "Folio", dependencies: ["FolioObjC"],
                resources: [.copy("PrivacyInfo.xcprivacy")]),

        .testTarget(name: "FolioTests", dependencies: ["Folio"])
    ]
)
