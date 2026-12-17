# nytcHints

A command-line tool that shows hints for the NY Times Connections puzzle, so you can skip a web search that might reveal the answers.

## Usage

```
./run.sh mash              # Mashable hints for today
./run.sh cnet 2026-09-18   # CNET hints for a specific date
./run.sh tech              # TechRadar hints for today
```

## Adding a hint source

Each source is a URL plus a parser for the response.

1. Create a public type in `Sources/NytcHintsCore/Providers/` that conforms to `HintSource`:
   - `url(for:)` builds the page or API URL for a `PuzzleDate`.
   - `parse(_:for:)` turns the response `Data` into `[Hint]`. It must return hints only, never the answers.
2. Add a case for it to `SourceName` in `SourceRegistry.swift`.
3. Save a sample response as a test fixture and add a test for `parse`.

## App (iPhone, iPad and Apple TV)

`iPad/NytcHints.xcodeproj` is a UIKit app (displayed as "Connections") that runs on iPhone, iPad and Apple TV, iOS and tvOS 17 or later. The folder is still named `iPad` for historical reasons. The app uses the `NytcHintsCore` library from this package, the same code the command-line tool uses, so a new or fixed source works in both.

### Requirements

Xcode 27.3 or later. The project file is `NytcHints.xcodeproj/project.xcproj`, the JSON project format that is now the standard for all my projects, not the older `project.pbxproj`. Earlier Xcode versions can't open it.

### Running

Open the project in Xcode, pick an iPhone, iPad or Apple TV simulator, and run. The project is signed with team `66L4BNZZ49`. To run on a real device under a different team, change the team under Signing & Capabilities.

The `NytcHintsUITests` target holds smoke tests for the screen (controls, source switching, and cards or a status message). They use the live sites, so they accept either outcome of a load. Run them from Xcode with the NytcHints scheme.

## Layout

- `Sources/NytcHintsCore/`: shared models, sources, parsing and fetching
- `Sources/nytcHints/`: command-line argument handling and terminal output
- `iPad/NytcHints/`: app UI (iPhone, iPad and Apple TV)
- `Tests/NytcHintsCoreTests/`: tests for the shared code
