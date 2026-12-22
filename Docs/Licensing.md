# Licensing

## Stockfish

Stockfish 19 is GPL-3.0-or-later. The official source repository is included
as a pinned submodule at `ThirdParty/Stockfish`; its upstream `AUTHORS`,
`Copying.txt`, and source-file notices are retained. The official NNUE network
is obtained by `Scripts/fetch-stockfish.sh` and distributed as an application
resource. Distribution of binaries that contain or accompany Stockfish may
trigger GPL obligations, including providing the corresponding source and
required notices under the applicable license terms. Review the upstream
license and obtain appropriate legal advice for a distribution.

## Original code and dependencies

MobileStockfishExtension's original code is licensed under GPL-3.0-only; see
`LICENSE.md`. It uses Apple's system frameworks (ExtensionFoundation,
Foundation, SwiftUI, and XCTest) and the official Stockfish source/network.
No third-party runtime package or cloud service is used.

## No legal conclusion

Process isolation is a technical design and does not by itself determine
whether a host application is legally independent of GPL-covered software or
what obligations apply. This repository does not claim that a proprietary
application is exempt from GPL requirements, or that App Store distribution
is legally approved. Integrators are responsible for reviewing their
architecture, distribution, license compatibility, and obligations with
qualified counsel.
