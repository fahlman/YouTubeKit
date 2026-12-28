# YouTubeKit fork

## Purpose

`fahlman` owns [this fork](https://github.com/fahlman/YouTubeKit) of the
[YouTubeKit Swift package](https://github.com/alexeichhorn/YouTubeKit). It carries
a small set of patches for a macOS consumer. Keep the upstream package layout
and Apple platform support. Start with [usage and compatibility](README.md), the
[manifest](Package.swift) and the [integration record](https://github.com/fahlman/YouTubeKit/pull/1).
This guide describes the integration branch. Check which patches are present
before working on a single upstream contribution.

## Toolchain

| Toolchain | Checked 2026-12-28 |
| --- | --- |
| Xcode | 27.3 (27C47) |
| Swift | 6.4.4, language mode 5; [inherited Swift tools 5.9 manifest](https://github.com/fahlman/YouTubeKit/pull/1#issuecomment-8156764122) |
| SDK | macOS 27.3 |
| Minimum macOS | none; the manifest declares no minimum. The [recorded SwiftPM build](https://github.com/fahlman/YouTubeKit/pull/1#issuecomment-8156764122) targeted 12.0 for the library and 14.0 for tests. |

The README describes API availability from macOS 10.15. Recheck generated
targets when changing toolchains. The library runs bundled JavaScript using
Apple's JavaScriptCore. The upstream maintenance script uses Bash.
It pins no Bash or Node.js version.

## Commands

Run from the package root on a Mac with the selected Xcode, after checking
the local shared rules and machine availability.

- Build the library in Release mode with `xcrun swift build -c release --jobs 1`.
- Run the focused offline suite with the following command. SwiftPM's filter
  includes matching test classes that exist on the checked-out branch.
  The integration patches leave the cipher and parser unchanged, so the filter
  omits `CipherTests` and `ParserTests`. Run those classes when changing the
  corresponding components.

```sh
xcrun swift test --jobs 1 --filter 'AudioOnlyTests|PlayerScriptCacheTests|StreamDurationTests|RequestCancellationTests|HTTPStatusTests|ExtractionTests|ExtensionTests|ITagsTests'
```

- Launch and release commands are unavailable. The product is a library.

## Checks

- For documentation, verify references, branch names and commands against the
  repository. Run `git diff --check` on the change. There is no package-specific
  documentation checker.
- For code changes, run the affected offline tests. For an integration update,
  check the Release build and run the focused offline suite above.
  Before merging a consumer's pin change, verify the proposed commit in that
  consumer under its own build and test instructions.
- Unfiltered `swift test` includes live network and playback tests. Keep live
  verification separate. The local-only consumer uses Blender Foundation open
  movies and explicitly selects `methods: [.local]`.
- The inherited [Swift workflow](.github/workflows/swift.yml) targets pushes
  to `main` and pull requests into `main`. Its matrix builds Apple targets.
  The test step is commented out. It provides no checks for pull requests
  targeting `codex/local-streams`.

## Modules

- [YouTubeKit](Sources/YouTubeKit) is the only library target. `YouTube`
  coordinates metadata and stream queries. `InnerTube` handles player requests,
  `Extraction` interprets responses and `PlayerScriptCache` owns shared script
  state. `Models` exposes stream properties and queries. `Remote` implements
  the optional server method. Keep the local path independent of that service.
- [YouTubeKitTests](Tests/YouTubeKitTests) depends on the library and XCTest.
  The library never imports its tests. There are no external Swift package
  dependencies. The three [JavaScript resources](Sources/YouTubeKit/Resources)
  are packaged with the library.

## Tools

- Use Xcode in `/Applications/Xcode.app` via `/usr/bin/xcrun`. Verify the
  selection with `xcodebuild -version`, `xcrun swift --version` and
  `xcrun --sdk macosx --show-sdk-version`. If missing, install the required
  [Xcode release](https://developer.apple.com/support/xcode/) and select it in
  Xcode Settings under Locations. Xcode provides SwiftPM, XCTest and the SDK.
- Git is available through `/usr/bin/git`. Restore Apple's command line tools
  if it is missing.
- [update_resources.sh](Scripts/update_resources.sh) is an optional upstream
  maintenance tool. It fetches and rebuilds JavaScript using Git, Bash, Node.js,
  npm and curl. The checked-in resources suffice for builds and tests. Review
  resource refreshes separately, including the source revision and dependency
  versions. The script follows a moving source branch. macOS supplies
  `/bin/bash` and `/usr/bin/curl`. Use `command -v node` and `command -v npm`
  to check for both tools before maintenance. If needed, install Node.js with
  npm from [Node.js](https://nodejs.org/).

## Releases

The fork has no release workflow, release tags or tag pattern. No release
process is approved. Consumers use an exact published Git revision. A branch push
makes that revision fetchable but does not update a pinned consumer.

## Project rules

- Keep `origin/main` aligned with `upstream/main`. The patch set lives on
  `codex/local-streams`. [PR 1](https://github.com/fahlman/YouTubeKit/pull/1)
  tracks it and stays out of `main`. Issues are disabled on this fork.
  Record fork work on the relevant PR.
- The integration carries original-language selection
  [#167](https://github.com/alexeichhorn/YouTubeKit/pull/167),
  duration [#169](https://github.com/alexeichhorn/YouTubeKit/pull/169),
  script caching [#170](https://github.com/alexeichhorn/YouTubeKit/pull/170),
  HTTP errors [#171](https://github.com/alexeichhorn/YouTubeKit/pull/171) and
  cancellation [#172](https://github.com/alexeichhorn/YouTubeKit/pull/172).
  [Audio-only lookup](https://github.com/fahlman/YouTubeKit/pull/2) and the
  [upstream cache experiment](https://github.com/alexeichhorn/YouTubeKit/pull/137)
  are separate work. Check their status before assuming either is present.
- Fetch both remotes before integrating upstream changes. Compare behavior and
  regression coverage. Retire a patch once upstream covers it, preserve
  attribution and verify the combined revision. Update the consumer's
  `Package.swift` and `Package.resolved` together. Use a focused branch based on
  upstream for each upstream PR, leaving this guide and fork-only changes out.
- On the maintainer's Mac, `AGENTS.md` points to the installed shared rules and
  `CLAUDE.md` points to `AGENTS.md`. Keep both links local to avoid publishing a
  machine-specific path. Checkouts without a tracked guide can link locally to
  this file in the guide's worktree. Verify the targets when adding or retiring
  worktrees. Keep the source worktree available while other checkouts use it.
