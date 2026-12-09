# Roadmap

Phased implementation plan for the iOS and Android Tic-Tac-Toe apps described in
[`docs/GAME_DESIGN.md`](GAME_DESIGN.md) and [`docs/ARCHITECTURE.md`](ARCHITECTURE.md). Each phase
is implemented on **both platforms before moving to the next phase**, so the two apps never drift
far apart in capability — that running-side-by-side comparison is the entire point of this repo.

**Within each phase, iOS is implemented and verified first, then Android.** iOS runs against
Apple's real, official frameworks, so a phase's iOS half — once it builds and its tests pass — is
ground truth for exactly how that phase's APIs actually behave. Implementing Android second against
that already-verified reference is what makes this repo useful as a *check* on the OSS ports, not
just a demo: any place `bitzgroup/SpriteKit`/`GameplayKit`/`GKSKBridge`'s API shape or behavior
doesn't yet match Apple's real one surfaces immediately as "the Android port of code that already
works on iOS doesn't compile/behave the same," rather than staying latent. See
`docs/ARCHITECTURE.md`'s "Verifying parity" section for where discrepancies found this way get
recorded and fixed — the `spritekit-compose`/`GKSKBridge` nested-project-path bug found during
Phase 0 is the first example.

Checklist items are marked `[ ]` until done; update this file as work lands, the same convention
`bitzgroup/SpriteKit` and `bitzgroup/GameplayKit` use in their own `docs/ROADMAP.md`.

## Phase 0 — Repository scaffolding

- [x] Root docs: `README.md`, `CLAUDE.md`, `docs/GAME_DESIGN.md`, `docs/ARCHITECTURE.md`, this file
- [x] `main`/`develop` branch protection (PR required, no direct pushes, no force-push/deletion) —
      matching `bitzgroup/SpriteKit`/`GameplayKit`'s settings; required CI status checks added once
      `.github/workflows/ci.yml` existed (see below)
- [x] `ios/` (since renamed `apple-platforms/`, Phase 8) — Xcode project (project root, no extra nesting — mirrors `android/` being the Gradle
      root directly) generated via [XcodeGen](https://github.com/yonaskolb/XcodeGen) from
      `project.yml`, iOS 15+ deployment target, SwiftUI `App` presenting a blank `SKScene` via
      `SpriteView`, no game logic yet
- [x] `android/` — Gradle project skeleton; `SpriteKit`, `GameplayKit`, and `GKSKBridge` added as
      git submodules (currently tracking each repo's `develop` branch — see
      `docs/ARCHITECTURE.md`'s "Working with the submodules") and wired into
      `settings.gradle.kts`/`:app`'s `build.gradle.kts` per `docs/ARCHITECTURE.md`; `:app` presents
      a blank `spritekit-compose` `SKView`, no game logic yet
- [x] Both apps build and launch to a blank screen (`xcodebuild build` / `./gradlew assemble`,
      confirmed by installing and launching on a simulator/emulator) — see the note below on a
      `bitzgroup/SpriteKit` fix this surfaced
- [x] `bitzgroup/SpriteKit`'s `v0.1.0` had a real bug blocking `:spritekit-compose` and
      `bitzgroup/GKSKBridge`'s `:gkskbridge` from ever being embedded together (each required a
      different, incompatible Gradle project path for the shared `:spritekit` module — see
      [PR #24](https://github.com/bitzgroup/SpriteKit/pull/24) for the full explanation): fixed
      upstream, merged to `develop` then `main`, and republished as `v0.1.0` (replacing the
      original tag — nothing had consumed it yet, per the repo owner's direction).
      `android/SpriteKit` now tracks `develop`, which already includes this fix.
- [x] CI workflow (`.github/workflows/ci.yml`, `ios`/`android` jobs) for each app, then add both
      as **required** status checks on `main`/`develop` branch protection — closing the one gap
      noted above, bringing this repo's protection settings to full parity with
      `bitzgroup/SpriteKit`/`GameplayKit`. Along the way, fixed `.gitmodules` to use `https://`
      submodule URLs instead of `git@github.com:` — CI runners have no SSH key configured, so
      `actions/checkout`'s `submodules: recursive` would otherwise fail to clone them (public
      repos clone anonymously fine over HTTPS, so this has no functional downside).

## Phase 1 — Game model (GameplayKit)

Implemented independently in Swift (iOS, against Apple's `GameplayKit.framework`) and Kotlin
(Android, against `jp.co.bitz.gameplaykit`) from the same spec — see `docs/GAME_DESIGN.md`'s
"GameplayKit layer" section for the exact type/method shapes both must match.

- [x] `TicTacToeBoard`: pure rules, no GameplayKit dependency — 9-cell state, move legality/
      application, win/loss/draw detection (all 8 lines), matching the FourInARow-precedent split
      in `docs/GAME_DESIGN.md`'s "Game model" section. Also owns `unapplyMove(at:)` — see below.
- [x] Unit tests directly against `TicTacToeBoard`: win detection (all 8 lines), loss detection,
      draw detection, legal-move generation at various board states — on both platforms, no
      GameplayKit fixture needed (8 tests per platform)
- [x] `TicTacToePlayer` (`GKGameModelPlayer`), `TicTacToeMove` (`GKGameModelUpdate`)
- [x] `TicTacToeGameModel` (`GKGameModel`): wraps `TicTacToeBoard`, adds `copy()`/
      `setGameModel(_:)`, `gameModelUpdates(for:)` (ascending cell-index order — see the tie-break
      note in `docs/GAME_DESIGN.md`), `apply(_:)`, `score(for:)`, `isWin(for:)`, `isLoss(for:)`
- [x] Unit test: `TicTacToeGameModel.copy()` independence (mutating the copy never affects the
      original) — on both platforms (6 `TicTacToeGameModel` tests per platform total)
- [x] AI difficulty wiring: Easy (`GKRandomDistribution`), Normal (`GKMonteCarloStrategist`,
      `budget = 200`), Hard (`GKMinmaxStrategist`, `maxLookAheadDepth = 9`)
- [x] Unit test: Hard AI never loses, across a representative set of opening/mid-game board states
      — on both platforms. **iOS finding, later closed on both platforms:** this test caught a
      real bug in the first iOS implementation — a no-op `unapplyGameModelUpdate` corrupted the
      shared model mid-search and crashed, because Apple's real `GKMinmaxStrategist` backtracks
      via `unapplyGameModelUpdate` instead of always copying, unlike `bitzgroup/GameplayKit`
      `v0.1.0` at the time. Fixed on iOS by giving `TicTacToeBoard` a real `unapplyMove(at:)`.
      Rather than leave the platforms permanently asymmetric, `bitzgroup/GameplayKit` itself was
      then revised to match Apple's real mutate-and-backtrack strategy, so `TicTacToeGameModel` on
      Android now implements the identical real `unapplyGameModelUpdate` too. See
      `docs/GAME_DESIGN.md`'s "Game model" section and `docs/ARCHITECTURE.md`'s "Finding OSS/Apple
      discrepancies" section for the full story.
- [x] `GKStateMachine`/`GKState` turn flow: `TurnBeginState`, `HumanTurnState`, `AITurnState`,
      `TurnEndState`, `GameOverState`, with `isValidNextState(_:)` gating, coordinated by a new
      `TicTacToeMatch` type (game model + human/AI seat assignment from the coin toss +
      difficulty's strategist + the state machine itself) not called out as its own file in
      `docs/ARCHITECTURE.md`'s original source-layout sketch but added there now
      (`TicTacToeMatch.swift`/`.kt`)

**All 16 unit tests pass on both platforms** (8 `TicTacToeBoard` + 7 `TicTacToeGameModel` + 1 Hard
strategist, run via `xcodebuild test` / `./gradlew :app:testDebugUnitTest`), and both apps still
build clean (`./gradlew :app:ktlintCheck :app:detekt :app:assembleDebug` /
`xcodebuild ... build`). No SpriteKit/UI wiring yet — Phase 2.

## Phase 2 — Board rendering & input (SpriteKit + GKSKBridge)

Implemented independently against Apple's `SpriteKit.framework`/`GameplayKit.framework` (iOS) and
`jp.co.bitz.spritekit`/`jp.co.bitz.spritekit.compose`/`jp.co.bitz.gkskbridge` (Android) from
`docs/GAME_DESIGN.md`'s "Presentation" and "Marks as entities" sections.

**Both platforms implemented and verified.** iOS: `xcodebuild build`/`test` green, all 16 Phase 0/1
unit tests still passing, visually confirmed via simulator screenshot — menu, empty board, the
deferred "CPU thinking…" reveal when the coin toss gives the CPU the opening move, and a placed
mark. Android: `./gradlew :app:ktlintCheck :app:detekt :app:assembleDebug :app:testDebugUnitTest`
green, same 16 tests passing, visually confirmed on a physical device — menu, `crossFade` into
`GameScene`, tap-to-place with the AI's deferred reveal, win-line-ready state, and New Game
re-presenting a fresh board via `crossFade` again.

**iOS finding, fixed upstream in `bitzgroup/GKSKBridge`:** Apple's real `GKScene.entities` is a
get-only property — entities are added via `addEntity(_:)`/`removeEntity(_:)`, not by appending to
the array directly. `bitzgroup/GKSKBridge`'s `GKScene.entities` was a plain `MutableList` (settable/
appendable directly), a real API-shape gap from Apple's own shape — fixed there to match:
`entities` is now `List<GKEntity>` (get-only), mutated via new `addEntity(_:)`/`removeEntity(_:)`
methods. `docs/GAME_DESIGN.md`'s "Marks as entities" section was corrected to match.

**Android finding, fixed upstream in `bitzgroup/SpriteKit`:** two real gaps surfaced getting
`MenuScene`/`GameScene`'s `SKTransition.crossFade` navigation working the same way on both
platforms (a scene calling `view?.presentScene(nextScene, transition)` on itself, matching iOS's
`self.view?.presentScene(_:transition:)` exactly):

1. `SKScene` had no `view: SKView?` back-reference at all — Apple's real `SKScene.view` (set by
   whichever `SKView` is presenting it, `nil` once another scene replaces it) wasn't implemented,
   so there was no way for a scene to reach its own presenting view from inside itself. Added
   `SKScene.view` (get-only from outside; `SKView.presentScene`'s two overloads now keep it in
   sync on both the outgoing and incoming scene).
2. `:spritekit-compose`'s `SKViewState.presentScene(scene: SKScene)` had no
   `presentScene(scene, transition)` overload — `docs/ARCHITECTURE.md` in that repo already
   documented this call existing on `SKViewState`, but the implementation hadn't caught up. Added
   the missing overload, delegating to the wrapped classic `SKView`'s own transition-aware
   `presentScene`, matching what that doc already promised.

**Android finding, fixed in this repo's own app code (not an OSS/Apple discrepancy — a bug in this
app's Kotlin port):** `TicTacToeBoard` is a Kotlin `class` (a reference type) on Android, unlike
iOS's Swift `struct` (a value type). `GameScene`'s "diff the board before/after to find the AI's
newly-occupied cell" logic (needed because `AITurnState.didEnter` applies the AI's move
synchronously — see Phase 1) relied on `val boardBefore = match.gameModel.board` capturing an
independent snapshot, which is true on iOS (struct, copied on assignment) but not on Android (class
reference — `boardBefore` silently aliased the same mutable object `match.start()`/
`applyHumanMove` go on to mutate in place, making the diff always come up empty). Fixed by using
`TicTacToeBoard.copy()` (already existed, used elsewhere for `GKGameModel.copy()`) to take a real
snapshot. Caught by visual testing on a real device (the AI's move was applied to the model but
never rendered) rather than by a unit test — a good argument for adding a `GameScene`-level test
around this diffing logic if Phase 4's parity pass has room for one.

- [x] `GameScene`: 3×3 grid (`SKShapeNode` strokes), 9 tappable per-cell `SKShapeNode`s
- [x] `GameScene` owns a `GKScene` (`rootNode` = itself); `TicTacToeMarkEntity` (`GKEntity`) +
      `TicTacToeMarkComponent` (`GKComponent`) + `GKSKNodeComponent` per placed mark, handed to the
      `GKScene` via `addEntity(_:)` — see `docs/GAME_DESIGN.md`'s "Marks as entities" section
- [x] `X`/`O` marks as stroked `SKShapeNode` paths (not label glyphs — see the rationale in
      `docs/GAME_DESIGN.md`), owned by their entity's `GKSKNodeComponent`, placement pop-in
      `SKAction`
- [x] Status `SKLabelNode` (turn / thinking / result) and score row (`X` / `O` / `Draws`,
      in-memory only)
- [x] Win-line pulse animation on the three winning cells
- [x] `MenuScene`: difficulty picker, coin toss, `SKTransition.crossFade` into `GameScene`
- [x] New Game: re-present a fresh `GameScene` via `SKTransition.crossFade`
- [x] Wire `HumanTurnState`'s tap handling and `AITurnState`'s "thinking" delay (Phase 1) into the
      scene
- [x] Localization: `en` base + `ja` translation for every key in `docs/GAME_DESIGN.md`'s
      Localization table (iOS: `Localizable.xcstrings`; Android: `values/strings.xml` +
      `values-ja/strings.xml`) — no label hardcoded into a scene

## Phase 3 — Platform app shells

- [x] iOS: `TicTacToeApp.swift` presents `MenuScene` at launch inside an `SKView`/`SpriteView`
- [x] Android: `MainActivity.kt` presents `MenuScene` at launch inside `spritekit-compose`'s
      `SKView`
- [x] Both apps are playable start-to-finish end to end (menu → game → win/loss/draw → new game)
      at all three difficulties. **iOS:** `GameScenePlaythroughTests.swift` (new), driving
      `GameScene` end to end via `CellNode.touchesBegan` directly — real OS-level touch simulation
      isn't available in a unit test target, but this exercises the actual production path
      (`HumanTurnState.applyHumanMove` → `GKStateMachine` cascade → `AITurnState`) at all three
      difficulties, asserting each reaches `board.isGameOver`, plus a New Game check. Required
      loosening `GameScene.match`/`statusLabel`/`scoreLabel` from `private` to internal for test
      visibility (`@testable import`) — no behavior change. Note: `AITurnState`'s move applies to
      `match` synchronously (Phase 1), but revealing it is deferred via `SKAction.wait` (Phase 2),
      driven by a real `SKView` frame loop this headless test has none of — so a game that ends on
      the AI's move doesn't fire `handleGameOver()`/update `statusLabel` within the test itself,
      even though `match`'s model state is already correctly terminal; that visual reveal path was
      separately verified via simulator screenshots when Phase 2 landed. **Android:** verified
      manually on a physical device — all three difficulties played to a real terminal outcome (Easy:
      human win, Normal/Hard: CPU win) via actual touch input, each followed by a working New Game
      (fresh board, `humanMark`/`difficulty` preserved, running score carried forward correctly).

## Phase 4 — Parity verification

**Complete.** Both code-level/automated-test verification and an on-device visual pass (iOS
Simulator `iPhone 16`/iOS 18.5, Android Emulator `tictactoe_test`) are done, at both `en` and `ja`
locales, for all three difficulties.

- [x] Walk the full checklist in `docs/GAME_DESIGN.md`'s "Parity checklist" section against both
      apps. Code-level pieces (AI strategist config, `gameModelUpdates(for:)` ascending tie-break
      order, the `en`/`ja` string tables, entity wiring) are covered by the items below; the visual
      pass drove full games (menu → difficulty pick → coin toss → placing marks → block/win/draw →
      score row → New Game) on both an iOS Simulator and an Android Emulator at `en` and `ja`,
      screenshotting each step. Grid/mark/button layout, colors, and the `crossFade`
      `MenuScene`→`GameScene`/New Game transition all matched. One real, non-obvious difference
      observed and accepted rather than fixed: at the same nominal point size, iOS's default system
      font (San Francisco) renders visibly thinner than Android's (Roboto) for the Latin `en`
      strings — Japanese glyphs on both platforms read close in weight since CJK faces are
      inherently heavier at a given size. Colors/values are identical (`fontColor` is `.white`/
      `Color.WHITE` on both); the visible difference is each OS's own font rendering, not something
      this app controls, so it's recorded here rather than chased.
      **Real bug found and fixed by this pass:** Android's `score_row` string
      (`X: %1$d  O: %2$d  Draws: %3$d`) rendered with single spaces between segments instead of the
      double spaces `docs/GAME_DESIGN.md`'s Localization table specifies and iOS's
      `Localizable.xcstrings` already renders correctly — confirmed via `aapt dump strings` that
      Android's resource compiler collapses a run of 2+ literal whitespace characters in a plain
      string resource down to one, a well-known Android/AAPT behavior with no iOS equivalent (`.xcstrings`
      preserves whitespace exactly as authored). Fixed in both
      `android/app/src/main/res/values/strings.xml` and `values-ja/strings.xml` by escaping the
      second space of each pair as `\u0020`, which survives the collapse; re-verified byte-identical
      to iOS via `aapt dump strings` after rebuilding, and visually confirmed on the emulator.
- [x] Confirm Hard-mode AI is unbeatable and move-for-move identical to the other platform away
      from documented ties. `TicTacToeHardStrategistTests`/`Test` (Phase 1) already prove Hard
      never loses on each platform independently; added
      `TicTacToeHardStrategistParityTests`/`Test` on both platforms, asserting
      `GKMinmaxStrategist.bestMoveForActivePlayer()` picks the identical cell at four hand-verified
      unambiguous positions (the opening move, the reply to a corner opening, and two "block the
      only threat or lose" positions) — all pass on both platforms.
      **Investigation finding, not an OSS/Apple discrepancy:** an earlier version of this test
      compared entire played-out game move traces and found iOS and Android diverging partway
      through a game. Investigating showed this wasn't a strategist bug: `score(for:)` has no depth
      discount (`+1`/`-1`/`0` regardless of how many turns a win takes — see
      `docs/GAME_DESIGN.md`'s "Game model" section), so once Hard has a forced win available, a
      move that builds a fork scores identically to a move that wins immediately — a genuine tie
      outside what the "strictly-best-move" parity guarantee promises, not a bug. The test was
      redesigned around unambiguous positions instead of full-game traces for exactly this reason.
- [x] Confirm every localized string (`en` and `ja`) renders correctly on both apps. The `en`/`ja`
      string tables themselves are byte-identical to `docs/GAME_DESIGN.md`'s Localization table on
      both platforms (`apple-platforms/TicTacToe/Resources/Localizable.xcstrings` vs.
      `android/app/src/main/res/values{,-ja}/strings.xml` — the latter only after the `score_row`
      fix above). Every key confirmed rendering correctly on-screen, both locales, both apps, via
      the visual pass above: `menu_title`/`difficulty_*` on `MenuScene`; `status_your_turn`/
      `status_cpu_thinking`/`status_you_win`/`status_cpu_wins`/`status_draw`/`score_row`/
      `new_game` on `GameScene`, reached by playing full games (including deliberately losing, to
      surface `status_cpu_wins`, and playing to a forced draw, to surface `status_draw`). No
      truncation, wrapping, or missing-glyph boxes at either locale on either platform.
- [x] Confirm every placed mark is a `GKEntity`/`GKSKNodeComponent` (not a directly-added node) on
      both apps, with no stale entities left after New Game. iOS: confirmed by code
      (`GameScene.placeMark`/`TicTacToeMarkEntity`) and by two new
      `GameScenePlaythroughTests` cases — every human-placed mark is a `GKEntity` with a
      `GKSKNodeComponent` wrapping its node in `gkScene.entities`, and a fresh New Game's
      `gkScene.entities` is empty (`gkScene` exposed test-internal for this, same convention as
      `match`/`statusLabel`/`scoreLabel`). Android: confirmed by the same code-level review of
      `GameScene.placeMark`/`TicTacToeMarkEntity.kt` (identical shape to iOS); an equivalent
      automated `GameScene`-level test isn't currently possible without adding Robolectric (plain
      JVM unit tests can't construct a real `android.graphics.Path`-backed `GameScene`), so this
      stays a manual/code-review confirmation on this platform rather than an automated test.
- [x] Side-by-side screenshots/recording of both apps for the README. Captured during the visual
      pass above: menu (`en`/`ja`), an in-progress board, a forced draw, and a CPU win, on both
      platforms. Curating these into the actual README side-by-side layout is Phase 6's job (README
      updated with screenshots/GIFs) — this item is the capture, not the publication.

## Phase 5 — Polish (stretch, optional)

**Complete.** Not required for the parity story in Phase 4, but both `bitzgroup/SpriteKit`
(`SKEmitterNode`, `SKAudioNode`/`playSoundFileNamed`) already implemented everything needed, so all
three stretch items landed on both platforms. See `docs/GAME_DESIGN.md`'s new "Polish (Phase 5)"
section for the full spec each implementation is written against.

- [x] Win-particle burst (`SKEmitterNode`) — fires alongside the existing win-line pulse, one
      emitter per winning cell, particle texture rendered at runtime (a small white circle) rather
      than an imported image asset, auto-removed after its burst finishes. Verified on both an iOS
      Simulator and an Android Emulator: triggers on a CPU win with no crash, and the full test
      suites (23 iOS / 20 Android) still pass with the emitter code running inline in
      `handleGameOver()`.
- [x] Tap/win sound effects (`SKAudioNode` / `SKAction.playSoundFileNamed`) — `tap.mp3` on every
      placed mark, `win.mp3` on a decided game (not a draw); both files synthesized (sine-tone
      generation, not sourced) so they're license-free, then encoded to MP3 — the one format both
      platforms decode natively with no extra plumbing (Ogg Vorbis has no iOS decoder at all; Opus
      on iOS only decodes from a `.caf` container, not the `.opus`/Ogg-Opus files standard encoders
      produce, which would mean two different container files per sound and no true byte-identical
      asset — see `docs/GAME_DESIGN.md`'s "Polish (Phase 5)" section for the full comparison).
      Byte-identical between `apple-platforms/TicTacToe/Resources/Sounds/` and `android/app/src/main/assets/`
      (confirmed via `md5`).
      **Real bug found and fixed by on-device verification, not just a successful build:** the
      first Android implementation passed `"file:///android_asset/tap.wav"` to
      `playSoundFileNamed`, following the commonly-cited trick for playing APK assets via
      `MediaPlayer` — it built and ran clean, but on-device logcat showed `MediaPlayer error
      (-38, 0)` and no audible sound, silently swallowed by `SKMediaPlayerHandle`'s own
      `runCatching` wrapper around every native call (safe-by-design against crashing the render
      thread, but that also means a failure here has zero build-time or test-time signal). Fixed by
      having `GameScene` copy each asset to `Context.getCacheDir()` once per launch and pass that
      real absolute path instead.
      **Second finding: logcat alone wasn't sufficient verification either.** After the fix, the
      Android Emulator logged no more `MediaPlayer error` lines, but genuinely played no audible
      sound (confirmed by ear) — while the same build was clearly audible on the iOS Simulator. AVD
      config (`hw.audioOutput=yes`), the device's `STREAM_MUSIC` volume/mute state, and the host
      Mac's own output volume all checked out fine, pointing at the emulator's own QEMU/host audio
      passthrough (a known rough edge on Apple Silicon Mac hosts) rather than the app or
      `bitzgroup/SpriteKit`. Confirmed by re-testing on a physical device (Pixel 4a) — audible there,
      matching iOS. Same lesson as Phase 2's `GameScene` visual verification needing a physical
      device over the emulator: some fidelity gaps only the emulator has, and only a physical device
      settles them. `docs/GAME_DESIGN.md`'s spec was corrected to describe the real playback
      mechanism instead of the assumption that turned out wrong.
- [x] App icons — both platforms ship the same design (`#1A1A1A` background, white 2×2 grid,
      `GameScene`'s own board motif). iOS: added a 1024×1024 single-size `AppIcon.appiconset` (no
      icon existed before this phase). Android: upgraded from a flat non-adaptive vector to a real
      adaptive icon (`mipmap-anydpi-v26` background/foreground layers, foreground grid inset to the
      adaptive-icon safe zone) with a legacy `mipmap/ic_launcher(_round).xml` fallback for API
      24–25 (`minSdk = 24`, below adaptive icons' API 26 floor). Verified on an Android Emulator
      home screen — the system correctly derived a themed/monochrome icon from the foreground
      layer's alpha channel with no explicit `<monochrome>` layer needed.

## Phase 6 — Documentation & release

**Complete.**

- [x] README updated with screenshots/GIFs of both apps side by side — a `## Screenshots` section
      (menu + gameplay, iOS and Android side by side) with fresh screenshots taken from the actual
      `v0.1.0` build, saved under `docs/screenshots/`.
- [x] This file's phase checkboxes fully checked, `## Status` in `CLAUDE.md` updated to match
- [x] Tag `v0.1.0` once Phases 0–4 are complete and verified. Cut for all four repos this sample
      depends on, each via its own `release/<version>` branch merged into both `main` and
      `develop` per the Gitflow table above: `bitzgroup/tic-tac-toe` (`v0.1.0`, its first release),
      and `bitzgroup/SpriteKit`/`GameplayKit`/`GKSKBridge` (`0.1.0` each, re-cut from their prior
      `0.1.0` tags to include everything merged into `develop` since — see each release's own notes
      for exactly what that was). This app's own `android/SpriteKit`/`GameplayKit`/`GKSKBridge`
      submodule pointers now resolve to those three `0.1.0` tags.

## Phase 7 — Apple-parity audit (post-`v0.1.0`)

**In progress.** A pass over both apps' code, comments, and docs, looking for every place the
Android app has to be written differently from the iOS app because `bitzgroup/SpriteKit`/
`GameplayKit`/`GKSKBridge` behave or are shaped differently from Apple's frameworks. Each such
difference is treated as an OSS compatibility bug and fixed upstream, then the Android app is
changed back to match the iOS code — rather than being kept as a documented workaround.

- [x] `GKMonteCarloStrategist` must not require `unapplyGameModelUpdate` — verified against
      Apple's real framework on an iOS Simulator (`GKMonteCarloUnapplyCompatibilityTests`: a model
      with a no-op `unapplyGameModelUpdate` searches correctly, branching via `copy(with:)`
      exclusively). `bitzgroup/GameplayKit` had extended `GKMinmaxStrategist`'s mutate-and-backtrack
      requirement to Monte Carlo for symmetry; reverted in
      [GameplayKit#18](https://github.com/bitzgroup/GameplayKit/pull/18). `GKMinmaxStrategist`'s
      requirement (verified by Phase 1's on-device crash) is unchanged.
- [x] `SKAction.playSoundFileNamed`/`SKAudioNode(fileNamed:)` resolve a plain file name against
      the app's `assets/` folder in `bitzgroup/SpriteKit`
      ([SpriteKit#31](https://github.com/bitzgroup/SpriteKit/pull/31)), the way Apple resolves one
      against the app bundle. `GameScene.kt` now passes `"tap.mp3"`/`"win.mp3"` exactly like `GameScene.swift`,
      and its `cacheDir`-copy workaround (Phase 5) is gone. Verified on a physical Pixel 4a:
      `dumpsys audio` shows each clip's player going `started` → routed to the speaker → `stopped`
      after the clip's natural length, with no `MediaPlayer` errors in logcat.
- [x] `SKNode.setScale(_:)` added to `bitzgroup/SpriteKit` (same PR); `GameScene.kt` calls
      `markNode.setScale(0f)` like `GameScene.swift` instead of setting `xScale`/`yScale` separately.
- [x] Touch callbacks take Apple's shape in `bitzgroup/SpriteKit`
      ([SpriteKit#32](https://github.com/bitzgroup/SpriteKit/pull/32)) —
      `touchesBegan(touches: Set<SKTouch>, event: SKEvent?)` and siblings, with a persistent
      `UITouch`-like `SKTouch` queried via `location(node)` — instead of one pre-converted
      `SKTouch` per call. `CellNode.kt`/`ButtonNode` override the same signature as their Swift
      twins. Along the way this fixed `SKView` dropping every pointer but the first on a
      multi-touch move/cancel. Verified by playing on a physical Pixel 4a.
- [x] `Vector2.width`/`height` added to `bitzgroup/SpriteKit` (same PR; for its `CGSize` role), so the
      Android scenes read `size.width` like the iOS ones instead of `size.x`.
- [x] `SKTexture.size()` added (same PR), and texture-derived sizing matched to Apple's real defaults
      (checked on an iOS Simulator first): `SKSpriteNode(texture:)` sizes to its texture,
      `SKEmitterNode.particleSize` defaults to `(0, 0)` meaning "use the texture's size", and
      `SKAction.animate` gained Apple's `resize` parameter. Doesn't change this app's code (both
      apps set `particleSize` explicitly), but closes the gap for any other consumer.

## Phase 8 — Apple-platforms parity probes

`ios/` became `apple-platforms/`, and its XcodeGen project gained a `SpriteKitParity` scheme
(iOS + tvOS): a small host app, hosted unit tests, and UI tests that **record what Apple's real
SpriteKit does** for behavior `bitzgroup/SpriteKit` mirrors, so that behavior is checked against
the framework rather than against documentation, and the evidence stays in the repo instead of a
one-off simulator session. See `docs/ARCHITECTURE.md`'s "SpriteKit parity probes". tvOS was added
because Siri Remote presses — the Apple counterpart of Android TV remotes and D-pads — only exist
there. The game itself stays iOS-only; a tvOS/Android TV version of the game would be a
`docs/GAME_DESIGN.md` change first.

- [x] Point queries (`frame`, `contains`, `nodes(at:)`, `atPoint`) — the expectations of
      `bitzgroup/SpriteKit`'s `SKNodePointQueryTest`.
- [x] `SKView.isPaused`/`SKScene.isPaused` interaction, including across backgrounding. Caught a
      parity bug before release: Apple's `presentScene(_:)` also un-pauses a paused *view* and
      always un-pauses the incoming scene; `bitzgroup/SpriteKit` had kept a paused view paused.
- [x] Presses on tvOS: SpriteKit never delivers `UIPress`es to a scene by itself (not even with
      the `SKView` as first responder) — a tvOS game forwards them from its view controller.
      Forwarded remote buttons arrive as one `began` and one `ended` per press (also when held),
      with `up`/`down`/`left`/`right`/`select`/`playPause`/`menu` types; a `menu` press that's
      handled keeps the app in the foreground, one passed on up the responder chain leaves it.
      This reshapes `bitzgroup/SpriteKit`'s planned `presses*` support (its `PARITY_GAP_PLAN.md`
      I1 had assumed automatic delivery to the scene).
- [x] `GameplayKitParity` scheme (host-less unit tests, iOS + tvOS) for `bitzgroup/GameplayKit`
      and `bitzgroup/GKSKBridge`. Settled what GameplayKit's `PARITY_GAP_PLAN.md` section 1.3 had
      left open, and fixed three gaps upstream: `GKRandomDistribution.nextInt(upperBound:)` is a
      uniform draw over `lowestValue..min(highestValue, upperBound - 1)` (the port had capped
      `nextInt()`, piling excess onto the top value); `GKShuffledDistribution` never repeats a
      value across a reshuffle; `GKGraph.remove` cuts the removed nodes' connections and
      `GKGridGraph` also clears its lookup (the port had left removed nodes routable). Also found:
      Apple's `GKStateMachine` "successfully" enters an *unregistered* state, dropping to a `nil`
      current state — kept as a recorded deviation. For GKSKBridge: `GKSKNodeComponent`'s
      delegate behavior and `obstacles(fromNodeBounds:)`'s vertices (the rotated rectangle,
      through every ancestor's transform, the root's included).
- [x] These fixes, with the rest of the libraries' post-`0.2.0` work, shipped as the `0.3.0`
      releases of all three bitzgroup libraries; the submodules were bumped to their `develop`
      at that release.
- [x] `bitzgroup/SpriteKit`'s "everyday API, batch 1" (its `PARITY_GAP_PLAN.md` H1, N1, N2,
      A1–A4, A8, T5, C1): actions, node speed, the child-list API, sprite `scale(to:)`, shape
      initializers, `containedNodeSet()`. Recording them caught three long-shipped differences,
      fixed upstream: `scale(by:)` multiplies (the port added), `rotate(toAngle:)` interpolates
      straight to the target unless `shortestUnitArc` is set (the port always took the short way,
      ending on an equivalent angle rather than the target), and a sprite's `size` includes its
      scale (the port's ignored it). Also: `move(toParent:)` keeps only the position in place, not
      the rotation or scale.
- [x] `bitzgroup/SpriteKit`'s "everyday API, batch 2" (T1, T4, L2, N3 + A5, V2): named textures,
      `centerRect`, multi-line labels, the full node-search syntax, `ignoresSiblingOrder`. The
      probes pinned down what Apple doesn't document: `//` lists each node's children before
      searching deeper, a one-line label ignores `preferredMaxLayoutWidth`, a multi-line block
      aligns `.baseline` like `.bottom`, a missing image gives a 128×128 placeholder, and the
      port's existing draw order already matched Apple's default.
- [x] `bitzgroup/SpriteKit`'s physics queries (P1, P2): `SKPhysicsWorld.body(at:)`/`body(in:)`/
      ray casts and `SKPhysicsBody.node`/`area`/`isResting`/`joints`/`allContactedBodies()`.
      Recording them caught the port's physics units being off: Apple measures mass in meters of
      150 points and applies gravity in m/s² (so it falls 150× faster than the port did), fixed
      upstream. Also recorded: `body(in:)` matches padded bounding boxes, ray normals have length
      150, and `isResting` is never set by the simulation.
- [x] `bitzgroup/GameplayKit`'s P1 items (G1, G4): `GKCompositeBehavior`, and `GKObstacleGraph`
      connection locks plus `connectUsingObstacles(node:ignoring:)`/`(node:ignoringBufferRadiusOf:)`.
      Recorded: a member behavior's weight multiplies its goals' weights; a lock keeps only its own
      direction of a connection and never creates one; adding an obstacle reconnects nodes linked
      in from outside too. (A composite with goals of its own crashes Apple's agent update.)
- [x] These P1 items shipped as the `0.4.0` releases of `bitzgroup/SpriteKit` and
      `bitzgroup/GameplayKit` (`bitzgroup/GKSKBridge` had no changes and stays at `0.3.0`); the
      submodules were bumped to their `develop` at that release.
- [x] `bitzgroup/SpriteKit`'s scene lifecycle (S1, S2): `SKScene.sceneDidLoad()` and
      `SKSceneDelegate`. Recorded on iOS/tvOS: `sceneDidLoad` runs once, inside the initializer
      (the size already set; `SKScene()` is 1×1), never again on presenting or resizing. A delegate
      replaces the scene's own frame callbacks *per method* — one it doesn't implement still
      reaches the scene's override — in the order `update`, `didEvaluateActions`,
      `didSimulatePhysics`, `didApplyConstraints`, `didFinishUpdate`; it is held weakly, and a
      paused scene calls neither. Implemented upstream with the same per-method replacement;
      `sceneDidLoad` runs right before the first `didMove` there (a Kotlin superclass constructor
      can't safely call an override), and the delegate is held strongly.
- [x] `bitzgroup/GameplayKit`'s noise selection and remapping (G6, G7). Recorded on iOS/tvOS: every
      sampled `GKNoise`/`GKNoiseMap` value is clamped to `-1..1` while intermediate results aren't
      (the port clamped nothing — fixed upstream); the selection constructors squeeze the chosen
      component's `-1..1` range into its band of the selection axis, with evenly spaced default
      boundaries, the upper component on a boundary, and blend distances ignored. Apple's own
      remapping is broken — the curve remap raises an exception for any dictionary, the terrace
      remap isn't a terrace curve — so the port follows libnoise's curve/terrace modules there,
      as a recorded deviation.
- [x] `bitzgroup/GameplayKit`'s `GKRTree`, `GKSphereObstacle` and custom node classes (G2, G3,
      G5). Recorded on iOS/tvOS: a `GKRTree` query returns only elements its rect fully contains,
      not every one it intersects, and removal searches only child nodes whose bounds contain the
      rect passed; a `GKAgent3D` swerves around a `GKSphereObstacle` ahead and ignores one it would
      clear, and since Apple keeps 2D agents in 3D at (x, 0, y), a 3D agent avoids a circle at
      (x, 0, y) and a 2D agent a sphere at (x, z) — the port had 3D agents avoid circles as
      cylinders along z, fixed upstream; the `nodeClass:` graph initializers build every node the
      graph makes itself with the class's own initializer, while Swift's generic argument alone
      changes nothing. Implemented upstream as `GKRTree`, `GKSphereObstacle` and a `nodeFactory`
      parameter. Probing also found that setting an Apple agent's `speed` moves it along its
      heading (+z for a new 3D agent), which the port doesn't do yet (G10).
- [x] `bitzgroup/GameplayKit`'s agent speed and defaults (G10). Recorded on iOS/tvOS: an agent's
      velocity is always its heading times `speed` (a negative speed points it backward), capped at
      `maxSpeed` only on update; defaults are `maxSpeed`/`maxAcceleration`/`mass` 1 and `radius`
      0.5; a new `GKAgent2D` heads along +y with `rotation` wrapped into `0..<2π`, a new
      `GKAgent3D` along +z (its rotation matrix's first column). The port's `speed` was only a
      reading and its tunables defaulted to 0, so a default agent never moved — fixed upstream.
- [x] `bitzgroup/SpriteKit`'s `SKTouch.tapCount`, `timestamp` and `force` (I5). Recorded on an iOS
      simulator through the probe host app: quick taps close together count up (1, 2, 3), a pause
      or a tap far away starts over, each finger of a two-finger tap counts on its own, and a drag
      or long press keeps its count while it moves but ends with `tapCount` 0; `timestamp` is on the
      `systemUptime` clock; `force`/`maximumPossibleForce` are 0 without force-sensing hardware.
      Implemented upstream with Android's `ViewConfiguration` tap limits standing in for Apple's
      undocumented ones.
- [x] `bitzgroup/SpriteKit`'s `SKView.preferredFramesPerSecond` (V3). Recorded on iOS/tvOS at 60 Hz:
      the default is 60 and a set value reads back as set; the view runs at a whole fraction of the
      display rate — every requested rate from 11 to 60 was swept — and 0 runs once a second, while
      a negative rate or one above 60 runs at full rate. No simple rule fits the sweep exactly: the
      port picks the nearest fraction (ties going up), which matches all but 24 and 45 (Apple: 30),
      recorded as a deviation. Checked on an Android emulator (host GPU) by temporarily setting the
      rate in this app: 30, 20, 15 and 50 ran at about 29, 19, 15 and 59 fps.
- [x] `bitzgroup/SpriteKit`'s `SKLabelNode.color`/`colorBlendFactor`/`blendMode` (L1). Recorded on
      iOS/tvOS by pixel probes (`SKLabelColorParityTests`): defaults white/0/`.alpha`; `color`
      tints the text exactly as a sprite's tints its texture (each pixel multiplied by it, its
      alpha included, mixed in by the clamped factor); `colorize` animates labels; and a label
      alpha-blends whatever its `blendMode`. The same probes caught two sprite bugs in the port,
      fixed with it: an untextured sprite drew white unless `colorBlendFactor` was raised (Apple
      draws its color at any factor), and `color`'s alpha was ignored.
- [x] `bitzgroup/SpriteKit`'s `SKShapeNode.isAntialiased`/`blendMode`/`lineLength` (H2). Recorded
      on iOS/tvOS (`SKShapeNodeStyleParityTests`): antialiasing smooths outlines but never fills,
      and widens a drawn outline's frame by 0.85 points a side; `blendMode` applies to fill and
      outline like a sprite's; the frame includes a drawn outline (segments and caps, not
      miters); and simulators report `lineLength` as 0, so the port returns the documented real
      length instead. The probes also showed Apple's default `lineWidth` is 1 (the port's was 0),
      fixed with it. The port still draws outlines unsmoothed, tracked as SpriteKit's H3.
- [x] `bitzgroup/SpriteKit`'s antialiased `SKShapeNode` outlines (H3). Recorded on iOS/tvOS
      (`SKShapeNodeStyleParityTests`): each outline edge fades linearly over 1.7 screen pixels,
      opaque 1.12 inside the edge to clear 0.58 outside, and the fade scales with the node's own
      scale and with the scene's `scaleMode` (read back from the view, since `texture(from:)`
      ignores `scaleMode`). The port builds the same fade into the outline's geometry. Since both
      apps draw a 1080×1920 scene aspect-fit onto a phone, the fade spans well under a pixel
      there, so outlines change only by a partial pixel along diagonal and curved edges —
      matching iOS — as an emulator pass confirmed.
- [x] `bitzgroup/SpriteKit`'s `SKView` debug overlays (V4). Recorded on iOS/tvOS
      (`SKViewDebugOverlayParityTests`): every overlay is off by default; the statistics
      (`showsFPS`/`showsNodeCount`/`showsDrawCount`/`showsQuadCount`) share one line at the
      bottom right, `nodes:7 draws:3 quads:334  58.9 fps`, in white 10-point Menlo over black at
      30% opacity, 5 points in from the right; the node count includes the scene and hidden or
      plain nodes; `showsPhysics` outlines bodies with opaque (0.4, 0.8, 0.8) lines one pixel wide
      above the content. Apple draws `showsFields` broken on simulators, so the port accepts it
      but draws nothing. Neither app turns these on; an emulator pass with them switched on
      temporarily confirmed the port's overlays.
- [x] `bitzgroup/SpriteKit`'s `SKLabelNode.attributedText` (L3). Recorded on iOS/tvOS
      (`SKLabelAttributedTextParityTests`): it is `nil` by default; while set, it alone is drawn
      and sized — `text`, `fontName`, `fontSize` and `fontColor` are ignored, even for an empty
      string, and setting `text` doesn't clear it; text without attributes is 12-point Helvetica
      in black; ranges keep their own fonts and colors; `color` still tints; the multi-line and
      alignment settings apply. The port takes a `CharSequence` styled with Android spans. Neither
      app uses it; an emulator pass with styled labels added temporarily confirmed the port.
- [x] `bitzgroup/SpriteKit`'s `SKNode.copy()` (N4). Recorded on iOS/tvOS
      (`SKNodeCopyParityTests`): a deep copy of the subtree with no parent and every property
      kept; a new physics body (settings and velocity kept) and `userData` dictionary; constraints
      and textures shared; running actions copied but started over; a copied scene's camera and a
      crop node's mask point at the copies, and a scene's delegates aren't copied; a subclass keeps
      its class but not its own Swift properties. The port gives every node class an explicit
      `copy()`; a host app's own subclass overrides it via `copyInto` to keep its class. Neither
      app copies nodes; an emulator pass with copied shapes and buttons added temporarily
      confirmed the port.
- [x] `bitzgroup/SpriteKit`'s `SKView.delegate`, `shouldCullNonVisibleNodes` and
      `isAsynchronous` (V5). Recorded on iOS/tvOS (`SKViewDelegateParityTests`): both flags
      default to `true`; the delegate's `view(_:shouldRenderAtTime:)` is asked once a frame before
      `update`, with the same time, and not while the view is paused; answering `false` skips the
      frame's `update` and actions, and the next frame that runs catches up on the skipped time.
      The port implements the delegate and accepts both flags with no effect. Neither app sets
      them; an emulator pass with a delegate that skipped every other second confirmed the
      catch-up.
- [x] `bitzgroup/SpriteKit`'s `SKTextureAtlas(named:)`, `SKTextureAtlas(dictionary:)` and texture
      and atlas preloading (T2). Recorded on iOS/tvOS (`SKTextureAtlasParityTests`, against a
      `ParityAtlas.atlas` folder bundled with the probe host): texture names keep their extensions
      and are found with or without one; sizes are pixel sizes; an unknown name gives the 128×128
      placeholder and a missing atlas is empty; every preload calls back off the main thread; a
      stretched atlas texture keeps clean edges. The port packs an `assets/<name>.atlas/` folder at
      runtime. Recording the edges caught a port bug, packed textures bleeding into their
      neighbors when stretched, fixed with a border of repeated edge pixels. Neither app uses
      atlases; an emulator pass with the same atlas added temporarily confirmed the port.
- [x] `bitzgroup/SpriteKit`'s off-center `applyForce(_:at:)`/`applyImpulse(_:at:)` and spin from
      off-center contacts (P3). Recorded on iOS/tvOS (`SKPhysicsAngularParityTests`): a force or
      impulse at a point (in scene coordinates) turns the body by `r × F` with lengths in meters;
      bodies turn about their center of mass, so an off-center shape swings its node around it; a
      box landing on a corner turns flat and a sliding ball starts rolling. Recording it also
      showed Apple simulates in steps of 1/120 of a second whatever the frame rate, moving at most
      300 points and turning at most π/2 a step. The port gained clipped two-point contacts, an
      angular contact solver and the same substeps, so scenes now settle the same way at any frame
      rate (before, a box on a floor kept hopping at 20 frames a second and fell through it at 5).
      Neither app uses physics; an emulator pass with a tilted box, a sliding ball and an
      off-center impulse added temporarily confirmed the port.
- [x] `bitzgroup/SpriteKit`'s physics actions (A6): `applyForce`/`applyImpulse` (also at a point),
      `applyTorque`, `applyAngularImpulse`, `changeMass`, `changeCharge`, and a field's
      `strength`/`falloff` actions. Recorded on iOS/tvOS (`SKPhysicsActionParityTests`): force and
      impulse actions change the velocity as each frame's actions run, by the share of the push the
      eased progress moved that frame; one with no duration applies nothing and a reversed one
      pushes the same way; `strength(by:)` multiplies; `falloff(to:)`/`falloff(by:)` change nothing
      and never finish, holding up any sequence they're in. The port does the same, and gained a
      stored `SKPhysicsBody.charge`. Recording it also showed Apple's `easeIn` curve is `2t² − t³`,
      not the port's `t²`, and that `radialGravityField()` starts with a falloff of 2 — both added
      to the parity plan (A10, P6).
- [x] `bitzgroup/SpriteKit`'s action timing (A7), two deviations the port had recorded. On iOS/tvOS
      (`SKActionTimingParityTests`), `wait(forDuration:withRange:)` draws a new length on every
      run — each pass of a `repeat`, each node it runs on — while its `duration` reads as the base
      duration; and a `group` hands on the time its last action didn't need, so the next action in
      a sequence starts exactly where it would after a plain wait. The port now does both (it had
      drawn the length once, when the action was created, and had handed on no time after a group).
- [x] `bitzgroup/SpriteKit`'s compound and path-based physics bodies (P4): `init(bodies:)`, and
      `init(polygonFrom:)`, `init(edgeChainFrom:)` and `init(edgeLoopFrom:)` with a path. Recorded on
      iOS/tvOS (`SKPhysicsCompoundParityTests`): a compound collides with every part (a ball falls
      through the gap between two), sums their areas, turns about their shared center of mass, and
      takes the first body's density, restitution and friction; a compound nested in another
      collides but adds no area. Path bodies read only the first subpath; a polygon may be concave
      or clockwise and keeps its full area; a full circle's path makes an exact circle body, while
      other curves are flattened (more coarsely than the port flattens them). The port mirrors all
      of it, splitting concave polygons into convex pieces; Apple's NaN density for a compound with
      an edge body first is recorded but not mirrored.
- [x] `bitzgroup/SpriteKit`'s timing curves (A10). Recorded on iOS/tvOS
      (`SKActionTimingCurveParityTests`) by sampling a one-second `moveBy` frame by frame: every
      `SKActionTimingMode` is an exact cubic — `easeIn` is `2t² − t³`, `easeOut` its mirror
      `t + t² − t³`, and `easeInEaseOut` `3t² − 2t³`. The port had used `t²` and `2t − t²` for the
      first two (its `easeInEaseOut` already matched) and now uses Apple's. Neither app sets a
      timing mode, so neither changes.
- [x] `bitzgroup/SpriteKit`'s field defaults (P6). Recorded on iOS/tvOS (`SKFieldParityTests`):
      `radialGravityField()` starts with a falloff of 2 and the other kinds with 0, and every
      field's `minimumRadius` starts at `0.0045776367`. Recording it also showed how the gravity
      fields work: a field accelerates at `strength` m/s² (150 points/s²) divided by the distance
      from the field node in meters — never less than `minimumRadius`, which is in points — raised
      to `falloff`, for linear fields too, whose vector isn't normalized; mass doesn't matter. The
      port had used points rather than meters, ignored falloff on linear fields and normalized
      their vector; it now matches. Drag fields turned out to behave oddly on Apple — slowing a
      body non-linearly and, from a strength of about 0.1, driving it to the 36000 points/s speed
      cap — which is recorded and added to the parity plan (P7) rather than mirrored. Neither app
      uses fields.
- [x] `bitzgroup/SpriteKit`'s `SKConstraint.referenceNode` and point-based `distance`/`orient`
      constraints (C2). Recorded on iOS/tvOS (`SKConstraintParityTests`): `referenceNode` starts
      as `nil`; position and distance ranges are measured in its coordinates (the parent's by
      default), including its scale and rotation, and a point target is in the parent's
      coordinates unless another node is given. With a reference node rotated relative to the
      parent, Apple's `zRotation`/`orient` results don't follow that model — a node already within
      range can still be moved — and a distance constraint with a reference node gives a NaN
      position once the node sits on its target; those are recorded and added to the parity plan
      (C3) rather than mirrored. Neither app uses constraints.
- [x] `bitzgroup/SpriteKit`'s `SKKeyframeSequence` modes and editing (E2). Recorded on iOS/tvOS
      (`SKKeyframeSequenceParityTests`): `interpolationMode` starts as `.linear` and `repeatMode` as
      `.clamp`; `.step` holds the latest keyframe reached; `.spline` is a cubic Hermite curve, flat
      at the end keyframes, whose other tangents weight the change on each side by the opposite
      side's time gap (Catmull-Rom when evenly spaced); `.loop` wraps the time by the last
      keyframe's time. Times are never sorted — not by the initializer, not by `addKeyframeValue`
      or `setKeyframeTime` — sampling limits the time to the last keyframe's, and equal times sample
      as the later keyframe. Only numbers and colors (each unpremultiplied component) interpolate;
      anything else samples as `nil`. Since a spline mixes up to four keyframes, the port's sequence
      now takes an interpolator for its value type when it's created, and `sample` takes only the
      time, as on Apple. Neither app uses keyframe sequences.
- [x] `bitzgroup/SpriteKit`'s `SKEmitterNode` keyframe sequences, `targetNode`, `particleRenderOrder`
      and `particleAction` (E1). Recorded on iOS/tvOS (`SKEmitterParityTests`) by rendering one
      particle and reading its pixels back. `particleAlphaSequence`, `particleScaleSequence` and
      `particleColorBlendFactorSequence` replace their value, range and speed, sampled by the
      fraction of a particle's lifetime it has lived; `particleColorSequence` replaces only the
      color, and the blend factor mixes color and opacity from opaque white toward the particle
      color. With a `targetNode`, particles stay where they were born when the emitter moves, move
      with the target and take its opacity, and their motion and size ignore the emitter's rotation
      and scale. Apple draws the newest particle on top in every `particleRenderOrder`, ignores
      `particleZPositionSpeed`, and on simulators runs `particleAction` on no particle; the port
      accepts all three with no effect. The defaults turned out to be `emissionAngle` `π/2`,
      `particleLifetime` `0` and a transparent white `particleColor`, which the port now matches.
      Both apps set every one of those explicitly for their win-particle burst, so neither changes.
- [x] `bitzgroup/SpriteKit`'s tile-map `fill(with:)`, `mapSize`, color properties,
      `SKTileGroup.empty()` and `placementWeight` (M1). Recorded on iOS/tvOS
      (`SKTileMapParityTests`): `fill` and the filling initializer never automap and use the
      group's first rule; a grid map's `mapSize` is its unscaled tiles; Apple stores a tile map's
      `color`/`colorBlendFactor` but never draws them, while `blendMode` is drawn; placing
      `empty()` clears a cell; placement weights pick proportionally, evenly when all are `0`.
      Apple's `enableAutomapping` turned out to default to `true`, which the port now matches.
      Neither app uses tile maps.
- [x] `bitzgroup/SpriteKit`'s door transitions and `pausesIncomingScene`/`pausesOutgoingScene`
      (X1). Recorded on iOS/tvOS (`SKTransitionParityUITests`) from screenshots taken part-way
      through a transition, with the progress bracketed by the host's elapsed time: each door is
      half its scene, moved without scaling by half the view and eased `3t² − 2t³`; `doorway`'s
      incoming scene comes forward over black from about 0.42 of its size. Both pause flags default
      to `true` (`SKTransitionParityTests`); a paused scene gets no `update(_:)` until the
      transition ends, and both scenes are un-paused then. The port had kept the incoming scene
      running during a transition, so the Android app's game scene now waits out the menu's
      half-second cross-fade before it starts, as the iOS app's always has.
- [x] `bitzgroup/GKSKBridge`'s `tileMapNodes` (K3), Apple's
      `SKTileMapNode.tileMapNodes(tileSet:columns:rows:tileSize:from:tileTypeNoiseMapThresholds:)`.
      Recorded on iOS/tvOS (`GKNoiseTileMapParityTests`) with noise maps whose samples were set
      directly: one map per threshold plus one; map 0 full of the first group, map `k` holding group
      `k` wherever the noise is at least threshold `k − 1`; each cell's noise the mean of 3 × 3
      linearly interpolated samples at 1/6, 1/2 and 5/6 of the cell, clamped to the last sample.
      Bisecting the threshold per cell is what showed the 3 × 3 averaging: single-point sampling
      matched everywhere but the last cells. It also showed that Apple names every new
      `SKTileMapNode` `"Default Tile Map"`, which `bitzgroup/SpriteKit`'s now does too.
- [x] `bitzgroup/GKSKBridge`'s `obstaclesFromNodePhysicsBodies` (K2), Apple's
      `SKNode.obstacles(fromNodePhysicsBodies:)`. Recorded on iOS/tvOS (`GKPhysicsObstacleParityTests`).
      Each obstacle is the body's outline in scene space:
      - A rectangle or polygon gives its vertices, counterclockwise from the first one given.
      - A circle gives an octagon at scene-space angles.
      - An edge chain gives its points; a loop repeats its first point.
      - A body of one part gives that part.

      A single edge, a body of several parts and a concave polygon give no obstacle, nor does a
      node without a body. Apple's framework crashes for a node outside a scene. It also reads the
      transform its physics engine last synced, so a node moved after its body joined the scene
      keeps its old obstacle until a frame runs. Since Apple keeps body shapes private,
      `bitzgroup/SpriteKit` gained a `physicsBodyOutline` function for the bridge to read. Recording
      this showed that a clockwise polygon keeps its first vertex when reversed, which the port now
      matches. It also showed two scaling differences, now recorded as SpriteKit's P8:
      - Apple scales a body only by scale changes made after the body is attached.
      - Apple gives a circle under a non-uniform scale the radius `r·√((sx² + sy²)/2)`.

      Neither app uses physics.
- [x] `bitzgroup/GKSKBridge`'s `SKTexture(noiseMap)` (K4), Apple's `SKTexture(noiseMap:)`.
      Recorded on iOS/tvOS (`GKNoiseTextureParityTests`) by reading the texture's pixels back:
      - The texture has one pixel per sample, with sample row 0 at the bottom.
      - Each pixel is an opaque gray `(v + 1) / 2 × 255`, rounded down in double precision, so
        `-0.2` as a `Float` gives 101, not float arithmetic's 102.
      - Values outside `-1...1` are clamped.

      Apple colors the texture with the noise's `gradientColors`, which `bitzgroup/GameplayKit`'s
      `GKNoise` doesn't have, so the port always gives the default gray. It's built on
      `bitzgroup/SpriteKit`'s public `SKTexture(bitmap)`, so SpriteKit needed no change. Neither app
      uses noise.
- [x] `GKEntity`/`GKComponent` `copy()` (`bitzgroup/GameplayKit`'s G9), recorded on iOS/tvOS
      (`GKEntityCopyParityTests`) to decide whether the port should add it:
      - An entity holding a component the game defines, or an entity subclass the game defines,
        copies to `nil`, which crashes a Swift caller.
      - An entity made only of framework classes copies as if archived: a `GKSKNodeComponent`'s
        node is duplicated, but an agent loses its position and speeds.
      - A component copied alone is a new, unattached instance with none of the original's state.

      Since Apple's `copy()` can't copy a game's own entities, the port records this as a
      deviation rather than adding `copy()`. The iOS app copies no entities.

- [x] `bitzgroup/SpriteKit`'s `dragField` (P7). Recorded on iOS/tvOS (`SKFieldParityTests`), frame
      by frame against a model of Apple's drag:
      - The drag is a force of `strength` newtons per (meter per second) squared against the
        body's whole velocity, so it grows with the square of the speed and slows a lighter body
        more.
      - It weakens with `falloff` like the gravity fields.
      - It's integrated explicitly every 1/120 s. That's why a strong drag overshoots: it reverses
        the body faster each substep until the body reaches the 36000 points/s speed cap.

      The port's drag was a plain `−strength × velocity` acceleration that ignored mass and
      `falloff`. It now does the same as Apple for physics bodies. Neither app uses fields.

- [x] `bitzgroup/SpriteKit`'s automapping rule choice (M2), recorded on iOS/tvOS
      (`SKTileAutomapParityTests`) by naming each rule's definition and reading back what every
      cell got:
      - With a rule for every mask, a tile takes the rule for its four edge neighbors; diagonal
        neighbors never count.
      - With an Xcode adjacency group's 13 rules, placing one tile also paints its eight neighbors
        with the edge rules around it.
      - Placing the group on a cell that already holds it changes nothing, so a block placed tile
        by tile comes out uneven.
      - A tile no rule fits keeps its group but gets no definition.

      Since this undocumented brush depends on the order tiles are placed in, the port keeps its
      closest-mask matching and records the difference. Neither app uses tile maps.

- [x] `bitzgroup/SpriteKit`'s physics bodies under scale (P8). Recorded on iOS/tvOS
      (`SKPhysicsScaleParityTests`) with `body(at:)` queries and contacts, which agree:
      - A node's own scale counts only relative to its scale when the body was attached, so a
        body put on a node already at scale 2 keeps its given size. A copied node and a node a
        body is moved to each count from their own scale at that moment.
      - The node's ancestors' scale counts in full.
      - A rectangle stretches along each axis; a circle stays a circle of radius
        `r·√((sx² + sy²)/2)` under a non-uniform scale.

      The port applied the node's full current scale and took a circle's radius from its x
      scale; it now does the same as Apple. Neither app scales a physics body.

- [x] `bitzgroup/SpriteKit`'s blend modes and tint on partially transparent textures (R3).
      Recorded on iOS/tvOS (`SKSpriteBlendParityTests`) by reading back sprites composited over
      opaque and half-transparent backgrounds:
      - Apple composites premultiplied colors. With S the sprite's premultiplied color and D
        what's beneath it, each blend mode is one fixed blend: `alpha` S + D·(1 − Sa), `add`
        S + D, `subtract` D − S·Sa, `multiply` S·D, `multiplyX2` 2·S·D, `screen` S + D·(1 − S),
        `replace` S and `multiplyAlpha` S·D + D·(1 − Sa).
      - A tint multiplies each texel's unpremultiplied color and alpha by
        `mix(1, color, colorBlendFactor)`, translucent texels included.

      Measured on an Android emulator, the port drew a texture's translucent pixels at half
      their brightness (its textures were premultiplied but blended as if they weren't), handled a
      translucent node differently from Apple in `multiply`/`screen`/`replace`/`subtract`, and had
      no `multiplyX2`/`multiplyAlpha`. Its renderer now works in premultiplied color with Apple's
      blends, and the same emulator measurement matches Apple's values. Neither app sets a blend
      mode; the fix also brightens the Android app's anti-aliased label edges, which are
      translucent texels.

- [x] `bitzgroup/SpriteKit`'s `SKView.texture(from:)`/`texture(from:crop:)` (V6), the first use
      of an offscreen framebuffer (R1). Recorded on iOS/tvOS (`SKViewTextureParityTests`) by
      reading back the textures:
      - A texture covers the node's accumulated frame wherever the node is, with the node's own
        scale, rotation and alpha but not its ancestors'.
      - A crop rect is in the node's parent's space, and the part the node doesn't cover is
        transparent.
      - A hidden node gives a transparent texture, a node with nothing to cover gives `nil`, and
        a scene covers its whole size over its background color.
      - A parentless node's frame applies its own position, rotation and scale. The port's hadn't;
        that's fixed too.

      The port draws the subtree into an offscreen framebuffer and reads it back, one texel per
      unit, on the render thread only. Checked on an Android emulator with a test scene. Neither
      app renders to textures.

- [x] `bitzgroup/SpriteKit`'s `SKCropNode` masks per pixel (R2), on the offscreen framebuffer.
      Recorded on iOS/tvOS (`SKCropNodeParityTests`) by reading back the scene:
      - A sprite covers the mask wholly wherever its alpha reaches 0.05; a shape covers it by its
        alpha. The mask's color doesn't matter.
      - The mask is placed by its own transform in the crop node's space, wherever it is in the
        tree, with its own alpha but not its ancestors'. A mask that's also a child is drawn as
        content too.
      - Without a mask nothing is cropped; a hidden or empty mask hides everything.
      - The children draw at the crop node's place in the order and blend with what's beneath
        them; the crop node's own alpha doesn't apply to them, though `0` hides them.
      - Hit-testing ignores the crop, as the port's already did.

      The port draws the mask's coverage into a framebuffer the size of the one being drawn into
      and multiplies the children's colors by it. Recording also turned up port bugs, fixed too:
      without a mask the children were hidden, a mask that was also a child wasn't drawn, and the
      children were sorted among the crop node's siblings and took its alpha. Checked on an
      Android emulator with a test scene reading back the same pixels. Neither app uses crop
      nodes.

- [x] `bitzgroup/SpriteKit` takes Apple's shader source unchanged, on sprites, shapes and
      emitters (R4). Recorded on iOS/tvOS (`SKShaderParityTests`) by reading back the scene:
      - A shader's source uses `u_texture`, `v_tex_coord`, `v_color_mix`, `u_time`,
        `u_path_length`, `v_path_distance` and `SKDefaultShading()` without declaring them, and
        its uniforms and attributes too.
      - The color written is drawn as is, not multiplied by the node's alpha; the texture and
        `v_color_mix` are premultiplied, and `SKDefaultShading()` is what the node draws without
        a shader.
      - `v_tex_coord` grows right and up, in a sprite's whole texture even for a sub-texture,
        across a fill's bounding box, and across each particle.
      - A stroke's `u_path_length` is the path's length and `v_path_distance` runs from the
        path's start; a fill's `u_path_length` is `0`.
      - Attributes give each node sharing a shader its own value.
      - A shader that fails to compile draws the node as if it had none.

      `SKScene.shader` applies only with `shouldEnableEffects` set, to the whole scene, so it's
      left to the effect-node rendering (R1). The port puts declarations of the built-in symbols,
      uniforms and attributes before the source, uploads textures bottom row first, and passes
      path distances and attribute values as vertex attributes. Checked on an Android emulator
      with a test scene reading back the same pixels. Neither app uses shaders.

- [x] `bitzgroup/SpriteKit` draws an `SKEffectNode`'s children as one image, as Apple does (R1).
      Recorded on iOS/tvOS (`SKEffectNodeParityTests`) by reading back the scene:
      - With `shouldEnableEffects` set, the children are drawn into a transparent image and blend
        among themselves there. The image is drawn with the node's alpha, `blendMode` and
        `shader`, so a translucent effect node shows overlapping children as one layer. The
        children sort among themselves, at the node's place in the order.
      - A shader's `v_tex_coord` runs across the node's accumulated frame. That frame includes
        hidden children and reaches past the scene. `u_texture` is the image and `v_color_mix` is
        white at the node's alpha. A node whose frame has no area draws nothing.
      - With `shouldEnableEffects` cleared, the node is a plain node: its `blendMode` and `shader`
        don't apply. `shouldRasterize` changes nothing visible, since the image is drawn again
        whenever a child changes.
      - A scene is an effect node with `shouldEnableEffects` off by default. With it on, the
        scene's image covers its size, starts from its background and is drawn over that
        background. Its alpha, `blendMode` and `shader` apply to the image.
      - `calculateAccumulatedFrame` leaves out frames without an area, such as a plain node's own
        position.

      The port gives each effect node one render command carrying a group of its children's
      commands, drawn first into an offscreen framebuffer at the size the node is drawn. It makes
      `SKScene` an `SKEffectNode`, and fixes the accumulated frame to leave out frames without an
      area. Checked on an Android emulator with a test scene reading back the same pixels. Neither
      app uses effect nodes.
- [x] `bitzgroup/SpriteKit` composites transitions from images of the two scenes, as Apple does
      (R1, X2). Recorded on iOS/tvOS (`SKTransitionParityUITests`) from screenshots of a view
      paused part-way through, which the host's `-pauseAt` now allows:
      - Every effect is timed by `3t² − 2t³` except `doorway`'s doors.
      - `crossFade` fades the outgoing scene out over black as the incoming scene fades in over
        it. `fade` goes through its color.
      - `moveIn` comes in from the side its direction names. `push` and `reveal` move the outgoing
        scene towards it.
      - The flips turn the scene over in perspective, moving it back as they turn, with the
        incoming scene on the back. `doorway`'s doors swing away linearly by 0.75π in
        perspective, darkening as they turn. Both are fits to the recorded frames, within 0.03.
      - Pausing the view holds a transition where it is.

      The port draws each scene into a view-sized offscreen framebuffer and draws those images
      through a projective transform in the view's normalized coordinates. Recording it fixed
      `fade` ignoring its color, `moveIn` coming in from the opposite side, and a paused view
      letting its transition run on. Checked on an Android emulator by replaying the probes'
      checks on screenshots of a paused test scene, and the Android app's crossFade from menu to
      game still plays.
- [x] `bitzgroup/SpriteKit` draws `SKShapeNode.glowWidth` as Apple does, which completes R1.
      Recorded on iOS/tvOS (`SKShapeNodeStyleParityTests`):
      - The glow is no blur. It is the antialiased outline's linear fade, in the stroke color,
        stretched `glowWidth` (in the node's units) further out on each side.
      - It covers the fill inside a closed outline and goes around round ends and the outer side
        of joins. Butt and square ends stop sharply, with or without a glow.
      - Where the fade meets a turn, its clear edge is the fade's width past the core's corner
        along the bisector, so inside a square's corners it is `√2` times steeper than outside.
      - A hard-edged outline draws no glow and leaves it out of its frame.

      The port builds the glow into the outline's antialiasing fringe, so it needs no offscreen
      pass. Recording it also fixed butt and square ends fading, and the fade's shape at turns.
      Checked on an Android emulator by replaying the probes' checks on a test scene's screenshot,
      and the Android app's board and marks still draw as before.
- [x] `bitzgroup/SpriteKit` builds textures from raw pixel data and adds `SKMutableTexture` and
      `SKTexture.usesMipmaps`, part of T3. Recorded on iOS/tvOS (`SKTextureDataParityTests`,
      `SKTextureMipmapParityUITests`):
      - Raw pixel data is premultiplied RGBA used as it is, its first row the bottom one (the top
        one when `flipped`). `rowLength` and `alignment` are ignored.
      - A mutable texture starts clear. `modifyPixelData` runs its block before returning, with
        the pixels as last written, and each change is drawn.
      - Changing `filteringMode` after a texture has been drawn applies.
      - `usesMipmaps` changed nothing visible on the simulators, so the port follows Apple's
        documentation.

      Recording it also fixed `filteringMode` changes after a texture's first draw being ignored.
      Checked on an Android emulator with a test scene's screenshots, and the Android app still
      draws as before.
- [x] `bitzgroup/SpriteKit` plays `SKAudioNode`s positionally, with `isPositional` and
      `SKScene.listener`, which completes U1. Recorded on iOS/tvOS
      (`SKAudioPositionalParityTests`, measuring the scene's audio engine output):
      - A sound fades by Apple's inverse-distance model, `60 / d` with `d` clamped to 60–400
        points, times the node's `volume`.
      - The distance is measured from the listener's position in the scene, from its own
        position if it isn't in the scene, or from the scene's origin without a listener.
      - The scene's anchor point and the listener's rotation change nothing, and there's no
        panning.
      - `isPositional = false` changed nothing on the simulators; the port plays such a node
        unfaded, as Apple documents.

      Checked on an Android emulator through AudioFlinger's track volumes (−14 dB at 300 points,
      −4.4 dB at 100, 0 dB when not positional).
- [x] `bitzgroup/SpriteKit` adds inverse kinematics (`SKAction.reach`, `SKReachConstraints`),
      which completes N5. Recorded on iOS/tvOS (`SKReachParityTests`, stepping frames through an
      `SKRenderer`):
      - The pose is solved once when the action starts, by cyclic coordinate descent from the
        end node's parent up to the root node.
      - Turns under 0.25° are skipped, and solving stops within a point of the target or when a
        pass turns nothing. Each rotation stays within `-π..π` and its joint's limits, and bones
        ignore scale.
      - The joints then turn linearly to the solved pose.
      - A velocity's duration is set when the action is made, from the end node's path over the
        first seven eighths of the way.

      The port reproduces all 32 recorded poses. Checked on an Android emulator with a sprite arm
      reaching a target.
- [x] `bitzgroup/SpriteKit` adds the remaining field kinds and `SKPhysicsWorld.sampleFields(at:)`,
      the first half of P5. Recorded on iOS/tvOS (`SKFieldKindsParityTests`), with fields working
      in meters and their forces in newtons on a body's mass:
      - Spring, electric and magnetic fields have Apple's default falloffs (−1, 1 and 1). Any
        nonzero charge, of either sign, switches the magnetic field on equally.
      - A vortex accelerates a body at `strength / mass²`, and not at all while `|strength × mass|`
        is below 2⁻¹⁵.
      - Noise is a force, and turbulence an acceleration growing with the square of the speed.
      - A custom field's evaluator gets the body turned by the field's rotation, plus the world's
        running time.
      - Linear fields turn with the field node.
      - `sampleFields` sums the forces on a 1 kg unit charge at rest.

      Noise and turbulence use the port's own noise. Checked on an Android emulator with bodies
      circling under a vortex plus a spring field.
- [x] `bitzgroup/SpriteKit` adds `SKRegion`, `SKFieldNode.region` and an enforced
      `isExclusive`, part of P5. Recorded on iOS/tvOS (`SKRegionParityTests`):
      - A circle contains its edge, and a radius of 0 or less contains every point.
      - A rectangle is centered on the origin and leaves out its edges.
      - A path fills by the even-odd rule, with its edges included.
      - `byDifference(from:)` takes its argument away from the receiver.
      - A field acts on a body whose center is in its region, in the field node's coordinates.
      - An exclusive field shuts out every other field where it acts. Of several exclusive
        fields, the one that joined the scene first wins.

      Reading `SKRegion.path` crashes on the simulators, so it isn't recorded. The probes also
      found that a field's strength changes with its node's scale, which the port ignores
      (logged as P9). Checked on an Android emulator with bodies inside a region and under an
      exclusive field.
- [x] `bitzgroup/SpriteKit` reports `SKPhysicsContact.collisionImpulse`, part of P5, where it
      had always been 0. Recorded on iOS/tvOS (`SKCollisionImpulseParityTests`):
      - The value is the normal impulse at the first contact point, in kilograms times points
        per second. A ball reports its mass times its change of speed, with the bounce included.
      - Friction doesn't count.
      - A box landing flat reports about half, since its two corners share the push.
      - `didEnd` reports the impulse of the last step in which the bodies touched.

      For a pair that doesn't collide, Apple reports a number that grows with the square of the
      speed; the port reports 0. Checked on an Android emulator, where balls hitting a floor
      report Apple's exact numbers.
- [x] `bitzgroup/SpriteKit` solves joints as Box2D 2.3 does, with limits and reaction forces,
      completing P5's joint item; its joints had only moved bodies, never turned them. Recorded
      on iOS/tvOS (`SKPhysicsJointParityTests`, stepping frames through an `SKRenderer`):
      - A box pinned at one end swings like a pendulum, a fixed joint welds, and a sliding
        joint's axis turns with `bodyA`.
      - Bodies a joint connects neither collide nor report contact.
      - Pin angle limits and sliding distance limits are measured from the bodies' placement
        when the joint is added. A body is stopped the step after it passes a limit and moved
        back to 2° or 0.675 points past it.
      - A pin's `frictionTorque` is a motor's torque in newton-meters, driving at
        `rotationSpeed`.
      - `reactionForce`/`reactionTorque` are the impulses the joint gave `bodyB` in the last
        1/120-second step; a pin's torque counts only its limits.

      The port reproduces the recorded positions and rotations to within about a thousandth of a
      point. Checked on an Android emulator with a limited pin, a motor, a weld, a rail and a
      rope.
- [x] `bitzgroup/SpriteKit` scales field nodes' fields as Apple's do (P9); its fields had
      ignored their node's scale. Recorded on iOS/tvOS (`SKFieldScaleParityTests`):
      - With its parents' scales included, a field is `√|xScale × yScale|` times stronger.
      - The distance and direction a field acts along are the body's offset divided by the
        scale: along the scene's axes for radial, spring, electric, magnetic, vortex and drag
        fields, after turning it by the field's rotation for noise, turbulence and custom fields.
      - A linear field's vector isn't scaled, and a custom field's force isn't multiplied.

      Recording it also found that a velocity field sets its vector in meters per second whatever
      its strength, falloff, rotation or scale (the port used the vector times `strength` in
      points per second), and that noise fields are sampled with the field's rotation; both fixed
      in the port. Checked on an Android emulator with a scaled velocity field and a scaled,
      turned linear field.
- [x] `bitzgroup/SpriteKit` adds the texture-driven velocity field (`velocityField(with:)`),
      completing P5. Recorded on iOS/tvOS (`SKTextureVelocityFieldParityTests`), Apple's isn't
      what its documentation suggests:
      - The texture is a lookup table indexed by the body's own velocity at the start of the
        step, turned by the field's rotation, not a map of the scene: column
        `width / 2 + v.x × width`, row `height / 2 + v.y × height` from the top, `v` in meters per
        second, truncated towards zero. A velocity outside the texture stops the body.
      - A texel's red and green bytes `c` are `(c − 127) / 127` m/s times alpha over 255, and
        the velocity set is that times `(strength × √|xScale × yScale| / d^falloff)²`, with no
        gravity added.
      - `texture` reads back `nil` on velocity fields, and a copy of a texture field sets no
        velocity.

      Checked on an Android emulator with real bitmaps: a gradient field under gravity, a
      sub-texture and a field whose texture was taken away.
- [x] `bitzgroup/SpriteKit` adds noise textures (`SKTexture(noiseWithSmoothness:size:grayscale:)`,
      `SKTexture(vectorNoiseWithSmoothness:size:)`), T3's remaining item apart from normal maps.
      Apple's pixels are the same every time, on iOS and tvOS alike, but undocumented, so only
      their structure is recorded on iOS/tvOS (`SKNoiseTextureParityTests`) and the port uses its
      own noise:
      - The size is rounded to whole pixels, and values span `14..240`.
      - Grayscale noise has the same value in every channel, alpha included; color and vector
        noise are four independent channels with the colors capped at alpha.
      - The smoothness, not clamped, sets the feature size in pixels whatever the texture's size.

      Checked on an Android emulator by drawing each kind at several smoothnesses.
- [x] `bitzgroup/SpriteKit` adds node focus (`SKNode.focusBehavior` and Apple's focus-environment
      members), I2. `SKNodeFocusParityTests` (iOS/tvOS) records the default, `canBecomeFocused`,
      `copy()`, each node's focus environment, and which nodes a presenting `SKView` offers the
      focus system: focusable or occluding ones that are interactive, visible and not
      transparent. `SKNodeFocusParityUITests` (tvOS) records that on the tvOS 27.2 simulator
      Apple's focus engine reports every node "not visible onscreen", so a preferred node takes
      focus but the remote never moves it and the node gets no presses; the port follows Apple's
      documentation there, with its own nearest-node pick for forwarded arrow presses. The probe
      host gains a `focus` scenario for it.

      Checked on an Android emulator with D-pad key events over four focusable squares and an
      occluder.
- [x] `bitzgroup/SpriteKit` adds texture physics bodies (`SKPhysicsBody(texture:size:)`,
      `SKPhysicsBody(texture:alphaThreshold:size:)`), its new P10. `SKPhysicsTextureBodyParityTests`
      (iOS/tvOS) records them through point queries and areas: the strict alpha threshold and its
      default of about `0.05`; only the shape found first scanning rows from the bottom, connected
      by edges or corners, with holes filled; an outline about half a texel inside the solid
      texels; and no body for shapes under about 3 by 3 texels. Apple's tracing is undocumented, so
      the port traces its own outline, within a texel of Apple's.

      Checked on an Android emulator by dropping a ball onto an L-shaped texture body.
- [x] `bitzgroup/GKSKBridge` adds `obstaclesFromSpriteTextures(sprites, accuracy)`, Apple's
      `SKNode.obstacles(fromSpriteTextures:accuracy:)`, completing its K2; `bitzgroup/SpriteKit`
      adds `spriteTextureOutline(sprite, accuracy)` for it, an addition like `physicsBodyOutline`.
      No probe records it: on the iOS/tvOS 27.2 simulators Apple's function crashes for any sprite
      with a texture (its internal texture body fails to build), and on iOS even for an empty
      list, so the port follows Apple's documentation, tracing the texture as a texture body is
      traced.

      Checked on an Android emulator with a rotated L-shaped sprite at several accuracies.
- [x] `bitzgroup/SpriteKit` strokes the last segment of an open path that ends where it started
      (for example `SKShapeNode.points(...)` with its first point repeated at the end), as Apple
      does; it had been dropped as if the path were closed. Found while drawing the texture
      obstacles above; checked on an Android emulator.
- [x] This P2/P3 work shipped as the `0.5.0` releases of all three libraries (`bitzgroup/GKSKBridge`
      skipping `0.4.0` to share the number). Their parity plans now hold only out-of-scope items,
      and `bitzgroup/GKSKBridge`'s, being empty, is removed. This repo was released alongside as
      `v0.5.0`, numbered to match, with its submodules pinned to the three `0.5.0` tags; both apps
      report version `0.5.0`.
- [x] `bitzgroup/SpriteKit` adds `SKLightNode`, which its parity plan had left out of scope. The new
      `SKLightNodeParityTests` (18 tests, on iOS and tvOS simulators) record Apple's 2D lighting
      model by reading lit sprites' pixels back:
      - the light sits a quarter of the scene's smaller side above it;
      - diffuse, ambient and a white specular term make up the light, all but the ambient
        attenuated by `falloff`;
      - shadows are hard and follow the caster's alpha, and `shadowedBitMask` has no effect;
      - `generatingNormalMap` encodes normals Apple's way, with a default contrast of 12.

      The port implements this model, along with `normalTexture`, the lighting bit masks and the
      normal-texture actions. Its deviations are listed in its `docs/API_COMPATIBILITY.md`, under
      "Lighting". Checked on an Android emulator by redrawing the probes' cases and reading the
      pixels back: 6614 of 6616 checks matched within the probes' tolerances. The two misses are a
      flat normal texture coming out one step away from no normal texture, where Apple's values are
      identical.
- [x] `bitzgroup/SpriteKit` adds `SKWarpGeometry`, which its parity plan had left out of scope.
      The new `SKWarpGeometryParityTests` (27 tests, on iOS and tvOS simulators) record Apple's
      warping by reading warped sprites' pixels back:
      - a grid's positions are in the unit square of the node's frame, whatever its anchor point;
      - each cell is drawn as a bilinear mesh, cut in halves up to `subdivisionLevels` times until
        it bends less than 1.5 scene points, with no smoothing across cells;
      - a warped sprite's frame and hit testing follow its destination positions, but an effect
        node's frames ignore its warp;
      - `warp(to:duration:)` and `animate(withWarps:times:restore:)` interpolate from the node's
        grid as captured at start, and a warp action run on its own never calls its completion.

      The port implements this model, along with the warp actions. Its deviations are listed in
      its `docs/API_COMPATIBILITY.md`, under "Warping": it does call that completion, and
      `centerRect` doesn't apply to a warped sprite. Checked on an Android emulator by redrawing
      the probes' cases and reading the pixels back: all 65001 checks matched.
- [x] `bitzgroup/SpriteKit` adds `SKTransformNode`, which its parity plan had left out of scope.
      The new `SKTransformNodeParityTests` (25 tests, on iOS and tvOS simulators) record Apple's 3D
      transform node by reading projected sprites' pixels back and converting points:
      - the rotation is `Rz(z) · Ry(y) · Rx(x)` from the three angles, and children are projected
        orthographically through its transpose, so `zRotation` alone turns them clockwise;
      - the rotate actions turn a separate, hidden 2D rotation without changing `zRotation`;
      - nested transform nodes compose in 3D, through any nodes in between;
      - Apple's matrix differs from the transposed rotation in one entry, computed from the
        quaternion as `2w(x − y)` instead of `2(xz − wy)`, which stretches some nested rotations
        and keeps converting a point into the subtree from undoing converting it out.

      The port implements this model, Apple's matrix entry included, giving `SKNode` an internal
      2D rotation that actions, constraints, physics and inverse kinematics turn. It's described in
      its `docs/API_COMPATIBILITY.md`, under "3D transforms". Checked on an Android emulator by
      redrawing 13 of the probes' cases and reading the pixels back: all 32500 checks matched.
- [x] A refactoring pass found that `bitzgroup/SpriteKit`'s `moveToParent` and point conversions
      went wrong around nested transform nodes. Two more `SKTransformNodeParityTests` (27 tests in
      all) record that:
      - converting a point from one transform node's subtree into another's keeps its `z` in
        between;
      - `move(toParent:)` puts a node where `convert` would, through nested transform nodes and
        across subtrees.

      The port now carries such points and positions in 3D through both chains, as Apple does.
- [x] `SKAudioEngineParityTests` (6 tests) record how Apple's SpriteKit audio behaves around a
      scene's `audioEngine`, on iOS/tvOS simulators:
      - `mainMixerNode.outputVolume` scales the scene's audio linearly, one engine per scene;
      - pausing the view or the scene, or presenting another scene, stops the scene's engine, and
        running it again resumes its audio;
      - a removed `SKAudioNode` falls silent and plays again when added back;
      - `stereoPan`/`changeReverb` move their values without changing what's heard;
      - a waiting `playSoundFileNamed` lasts the clip's length from the moment it's made.

      `bitzgroup/SpriteKit` now mirrors all of it (`SKScene.audioEngine`, `SKAudioNode.stereoPan`/
      `reverbBlend` and their actions), and plays `playSoundFileNamed` clips through a shared
      `SoundPool`. Checked on an Android emulator: clip lengths are read, music stops on pausing,
      presenting another scene and backgrounding, and resumes after.
- [x] This work shipped as the `0.6.0` releases of all three libraries: `bitzgroup/SpriteKit`'s
      lighting, warping, `SKTransformNode` and scene audio engine, with `bitzgroup/GameplayKit` and
      `bitzgroup/GKSKBridge` (unchanged since `0.5.0`) numbered to match. This repo was released
      alongside as `v0.6.0`, with its submodules pinned to the three `0.6.0` tags; both apps report
      version `0.6.0`.

## Explicitly out of scope

- Persistence (win/loss record across app launches), accounts, networking/multiplayer — see
  `docs/GAME_DESIGN.md`'s "Deliberately out of scope for the MVP"
- Any SpriteKit/GameplayKit subsystem not motivated by Tic-Tac-Toe itself (physics, tile maps,
  camera/crop, shaders, pathfinding, agents/steering, noise, spatial partitioning) — exercising
  them here would be arbitrary rather than driven by the game, and the OSS libraries already cover
  those subsystems' own parity in their own READMEs/test suites
