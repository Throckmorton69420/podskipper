// swift-tools-version:6.0
// Pass 93 (his iPhone, 5 Dec, SIGABRT): AVFAudio reports some failures by throwing an Objective-C exception, which Swift
// can't catch, so the app closes. These few calls are made here, in Objective-C, and an exception comes back as an error.
import PackageDescription

let package = Package(
    name: "AudioGuard",
    platforms: [.iOS("18.0"), .macCatalyst("18.0"), .macOS("15.0")],
    products: [.library(name: "AudioGuard", targets: ["AudioGuard"])],
    targets: [.target(name: "AudioGuard", path: "Sources/AudioGuard")]
)
