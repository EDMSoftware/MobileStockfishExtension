# MobileStockfishExtension

### Native Stockfish chess analysis for iOS applications

**MobileStockfishExtension** is an open-source project designed to make the Stockfish chess engine available to iOS applications through Apple's ExtensionFoundation framework.

The goal is simple: **provide a reusable, high-performance, entirely on-device chess analysis engine that other applications can integrate without implementing their own Stockfish infrastructure.**

The project aims to isolate Stockfish in a dedicated application extension, expose its capabilities through a well-defined interface, and make chess-engine integration straightforward for developers.

## Project Goals

MobileStockfishExtension is designed around six principles:

1. **Fully offline:** All chess analysis runs locally on the device.
2. **Native performance:** Use Stockfish's optimized C++ engine and NNUE evaluation.
3. **Process isolation:** Execute Stockfish in a separate iOS extension process.
4. **Reusable architecture:** Support independent applications through a documented interface.
5. **Open source:** Make the engine integration available for community use and improvement.
6. **Simple integration:** Hide the complexity of native engine execution and interprocess communication.

## Architecture

The proposed architecture uses Apple's ExtensionFoundation framework to separate the chess engine from the application requesting analysis.

**Host Application**
- Sends chess positions and analysis requests.
- Receives evaluations, recommended moves, and variations.
- Controls analysis duration and cancellation.
- Remains responsible for its own user interface.

**MobileStockfishExtension**
- Hosts the native Stockfish engine.
- Accepts analysis requests.
- Manages engine configuration and execution.
- Returns structured analysis results.
- Operates independently of application-specific chess logic.

Communication is intended to use Apple's supported extension communication mechanisms, including XPC.

The implementation will be validated against iOS extension lifecycle, execution, and resource restrictions.

## Planned Capabilities

### Position Analysis

Analyze any legal chess position supplied in Forsyth-Edwards Notation (FEN).

Return:

- Best move
- Position evaluation
- Search depth
- Nodes searched
- Principal variation
- Mate scores
- Win/draw/loss estimates, where supported

### Multiple Principal Variations

Use Stockfish's MultiPV functionality to analyze multiple candidate moves.

Applications can request several leading continuations rather than only the engine's preferred move.

### Configurable Analysis

Planned configuration options include:

- Search depth
- Analysis time
- Number of principal variations
- CPU thread count
- Hash-table size
- Engine initialization and reset

### Asynchronous Execution

Analysis should not block the host application's user interface.

The extension will aim to support:

- Asynchronous requests
- Intermediate analysis updates
- Cancellation
- Completion notifications
- Error reporting

### Standard Chess Interfaces

The project will use established chess formats wherever practical:

| Format | Purpose |
|---|---|
| FEN | Describe chess positions |
| UCI | Communicate with Stockfish |
| UCI move notation | Represent moves |
| Principal variations | Represent calculated continuations |

The extension will not require applications to use a particular chessboard implementation or PGN library.

## Intended Platforms

### iOS and iPadOS

The initial implementation targets Apple platforms supporting the required ExtensionFoundation capabilities.

The precise minimum OS version will be established during development.

### .NET MAUI

A primary goal is compatibility with .NET MAUI applications through a small platform-specific integration layer.

The underlying extension should not depend on .NET MAUI.

### Other Applications

The public interface should also be usable by native Swift applications and other compatible frameworks.

## Demonstration Application

A separate open-source demonstration application, tentatively named **Stockfish Playground**, is planned.

It will demonstrate:

- Displaying an interactive chessboard
- Setting up arbitrary positions
- Importing FEN positions
- Requesting Stockfish analysis
- Displaying evaluations and best moves
- Exploring principal variations
- Starting, stopping, and configuring analysis

The demonstration will serve as both an integration reference and a testing environment.

## Non-Goals

MobileStockfishExtension is not intended to be a complete chess application.

It will not provide:

- A chessboard user interface
- Game management
- PGN editing
- Move-quality annotations such as `!`, `!!`, or `??`
- Tactical explanations
- Chess lessons
- Cloud-based analysis

These features belong in applications using the extension.

The extension's responsibility is to provide reliable access to Stockfish's analytical capabilities.

## Licensing

MobileStockfishExtension incorporates Stockfish, which is distributed under the **GNU General Public License version 3 (GPLv3)**.

The Stockfish-containing components will be distributed in accordance with the applicable GPL requirements, including source-code availability, copyright notices, and license information.

### Integration with Other Applications

One of the project's goals is to explore whether a separately executed Stockfish extension can be used by independently licensed applications.

However, **process isolation alone does not establish that a host application is exempt from GPL requirements**.

The licensing implications depend on the integration architecture, distribution arrangements, and whether the components constitute independent programs or a combined work.

Developers integrating MobileStockfishExtension are responsible for evaluating their own licensing obligations.

The project does not claim that using ExtensionFoundation automatically permits proprietary applications to incorporate GPL-covered software without additional obligations.

Compatibility between GPLv3 and App Store distribution requirements must also be considered.

## Development Roadmap

### Phase 1: Technical Feasibility

- [ ] Build Stockfish for iOS ARM64.
- [ ] Create a non-UI ExtensionFoundation extension.
- [ ] Establish communication with a host application.
- [ ] Initialize Stockfish inside the extension.
- [ ] Submit a FEN position.
- [ ] Retrieve the best move and evaluation.
- [ ] Verify execution on a physical iPhone.

### Phase 2: Analysis Interface

- [ ] Implement asynchronous analysis.
- [ ] Support configurable search limits.
- [ ] Return principal variations.
- [ ] Support MultiPV.
- [ ] Implement cancellation.
- [ ] Handle engine lifecycle and errors.

### Phase 3: Developer Integration

- [ ] Document the public interface.
- [ ] Create a Swift integration example.
- [ ] Create a .NET MAUI integration example.
- [ ] Document installation and configuration.
- [ ] Verify supported iOS versions.

### Phase 4: Demonstration Application

- [ ] Build Stockfish Playground.
- [ ] Implement an interactive chessboard.
- [ ] Support FEN import and export.
- [ ] Display live analysis.
- [ ] Support multiple variations.
- [ ] Publish integration examples.

### Phase 5: Release Readiness

- [ ] Benchmark performance on physical devices.
- [ ] Measure memory and battery consumption.
- [ ] Validate extension lifecycle behavior.
- [ ] Review GPL compliance.
- [ ] Validate App Store distribution requirements.
- [ ] Publish the first stable release.

## Contributing

Contributions are welcome.

Areas of particular interest include:

- Native Stockfish integration
- Apple ExtensionFoundation development
- XPC communication
- iOS performance optimization
- .NET MAUI interoperability
- Testing and documentation

The project aims to provide a useful foundation for chess application developers across the Apple ecosystem.

## Acknowledgments

MobileStockfishExtension builds upon [Stockfish](https://github.com/official-stockfish/Stockfish), the powerful open-source chess engine developed and maintained by the Stockfish community.

Stockfish is distributed under GPLv3.

This project is independent of the official Stockfish development team and is not an official Stockfish distribution.
