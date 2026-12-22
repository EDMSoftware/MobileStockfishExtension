# Building

## Requirements

- macOS with Xcode 26 or later and the iOS 26 SDK.
- Git, `curl`, `shasum`, and a working Xcode command-line toolchain.
- For simulator tests, an installed iPhone 17 or compatible iOS 26 simulator.
- For a physical device, an ARM64 iPhone running iOS 26 or later and a valid
  development signing identity/profile.

The project targets iOS 26 and ARM64 iPhones. Both generic iOS Simulator
(arm64 where available) and generic iOS device configurations are built by
the script. Device builds in CI do not sign; installing on a physical device
requires signing and has not been verified by this project yet.

## Stockfish source and network

Stockfish source is a submodule pinned to official release `sf_19`, commit
`edb0d9db6731067ec50ce619ff372b463bc4dd5d`. The required NNUE file is
`nn-1a298aa575a0.nnue`; it is not stored in Git due to its size. The fetch
script downloads it from official Stockfish network locations and verifies its
full SHA-256 digest:
`1a298aa575a085434d29027978dc36867fe9c5bcea9376654b7a8eba1e52dfc2`.

```sh
git submodule update --init --recursive
./Scripts/fetch-stockfish.sh
```

No network access is used during analysis. A build must fetch the source and
network once; Xcode packages the network into the extension and the test bundle.

## Build from VS Code or Terminal

Open the repository folder in VS Code and use its integrated terminal:

```sh
./Scripts/build.sh
./Scripts/test.sh
```

`build.sh` checks Xcode/iOS SDK versions, fetches and verifies the pinned
Stockfish resources, then builds the host, extension, and native adapter for
the iOS Simulator and generic iOS device. `test.sh` builds/runs XCTest on an
iOS Simulator. `build/DerivedData` and test results are ignored by Git.

## Build from Xcode

Open `MobileStockfishExtension.xcodeproj`, select the shared `MobileStockfish`
scheme, and choose an iOS Simulator or an iOS device destination. Run Build or
Test. Run `Scripts/fetch-stockfish.sh` in Terminal before the first build so
the NNUE network resource exists.

The scheme builds a genuine embedded `MobileStockfishExtension.appex` product.
The generic iOS build uses `CODE_SIGNING_ALLOWED=NO`; to deploy to hardware,
select a development team and provisioning profile in Xcode and sign the
containing app and extension with compatible identifiers.

## CI

GitHub Actions uses a macOS 26 runner, prints Xcode and iOS SDK versions,
verifies the submodule and NNUE asset, builds both simulator and device
configurations, runs the simulator XCTest suite, and uploads build/test logs
and the `.xcresult` bundle.

## Source updates

To update Stockfish, select an official stable release, change the gitlink to
that exact commit, update the expected commit and NNUE filename/hash in
`Scripts/fetch-stockfish.sh`, update the `EvalFileDefaultName`-dependent
resource references in the Xcode project/tests, and review the upstream
license and notices. Do not follow a moving branch or download a network at
runtime.
