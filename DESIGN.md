# Design: Ramsha

The **Echo** system: warm peach Liquid Glass, plum ink for what stays, coral reserved for actions and the moment of sending. Follows the Mac's light or dark appearance automatically.

Source of truth in code: `Sources/Ramsha/DesignTokens.swift` (tokens and metrics) and `Sources/Ramsha/Theme.swift` (surfaces, controls, pieces).

## Colour: one job each

| Token (`Color.Ramsha`) | Light | Dark | Job |
|---|---|---|---|
| `glassTint` | #FFF7F2 @ 86% | #22151B @ 88% | Tint over Liquid Glass on windows, panel, bubble, pop-ups, and sheets |
| `text` / `textSecondary` / `textTertiary` | #2B1822 / #6B5159 / #806670 | #FFEFE6 / #C8AEB5 / #B49AA3 | Primary text / subtitles & captions / disabled text only |
| `edge` / `fill` / `fillStrong` / `separator` | #2B1822 @ 14% / 6% / 10% / 10% | #FFF 12% / #FFEFE6 7% / 12% / 10% | Hairline borders, grouped rows, secondary buttons, dividers |
| `coral` / `onCoral` / `coralText` | #E9643F / #2B1208 / #B8361F | #FF8760 / #2B1208 / #FF8760 | **Actions and the moment of sending only:** main buttons, send progress, tour progress, sending echo |
| `plum` / `plumText` | #7B2D5B | #F0A9CF | Structure and anything arriving: toggles, badges, Accept, receive progress, links & small icons |
| `inkCard` / `onInk` / `onInkSecondary` / `inkFill` | #2B1822 / #FFEFE6 / #D9C2C9 / #FFEFE6 12% | #3A2430 / same | The phone card at the top of the menu bar panel |
| `sent` | #1E8A5C | #5AD39B | Status: ready, sent (filled dot) |
| `waiting` | #7383D6 | #8A93E8 | Status: phone away, waiting list — a pause, not a problem (ring) |
| `failed` | #B01E34 | #E8485F | Status: errors only (diamond) |

Why: peach glass feels warm and personal; coral stays unmistakable because it only ever appears on primary actions and active sends; plum separates incoming items and structure; green, blue-violet, and red stay strictly semantic and always pair with a distinct shape (`StatusShape`).

## Surfaces

- **Window glass (`WindowGlassBackground`):** real window-level Liquid Glass (`NSGlassEffectView`, clear style) on macOS 26+, `.hudWindow` frosted material before, tinted with `glassTint`. Text-heavy windows (Settings, Report a Problem, Feature Tour) pass `dense: true`, layering a second `glassTint` at 70% so the desktop behind barely shows.
- **Menu bar panel (`MenuPanelView`, 290 pt):** uses window glass (`ClearWindowBackground` switches the system panel background to clear glass). At the top sits the **ink card** (`brandCard()`, `inkCard` fill, `onInk` text) for the target phone; everything below it is a plain menu with 1 pt `separator` lines. "Add Another Device…" appears in single-device mode only when the phone is ready and nothing is sending or warning.
- **Main window (`SendWindowView`, 380 pt):** no ink card; the window glass is the surface. Top: device name and status line (`StatusShape`). Below: one drop area (`dropAreaRadius` 18 pt, `fill` background, dashed border when empty or dragging, file row once files are chosen). A full-width coral Send button (`buttonLarge` 44 pt) appears underneath when files are chosen.
- **Send bubble (312 pt) & Receive pop-up (320 pt):** floating glass surfaces (`bubbleRadius` 26 pt 52-tall capsule for the send bubble; `popUpRadius` 20 pt card with plum header/progress for incoming files and messages).
- **Sheets (`sheetSurface()`):** QR pairing (340 pt) and keyboard shortcuts (380 pt) use `glassTint` instead of plain white system sheets.
- **Settings (440×600) & Report a Problem (480×584):** dense glass, grouped rows (`groupSurface()`) with 1 pt separators, plum switches, key caps for shortcuts.
- **Feature tour (`WelcomeTour`, 720×632):** dense glass. A cover, then 13 feature steps along one straight path. The 16:9 stage (680×383) plays light or dark Echo demo clips (`Resources/TourDemos/<name>.mp4` and `<name>-dark.mp4`) matching `colorScheme`. At the top, one thin coral-filled progress segment per feature grouped by chapter; below, a plum icon badge, Readex Pro step title, detail line, and real shortcut key caps. Next (Return / →), Back (←), Esc closes.

## Controls and status

- **Buttons (`CapsuleButtonStyle`):** every button is a capsule in one of five kinds: `primary` (coral fill, `onCoral` ink-brown text, optional `↩` default-action hint), `incoming` (plum fill), `secondary` (`fillStrong` + `edge`), `onInk` (`inkFill` on the ink card), and `link` (`coralText`, no fill). Heights: `buttonSmall` 28 pt (13 pt text), `buttonRegular` 32 pt, `buttonLarge` 44 pt (buttons ≥ 32 pt use 15 pt text).
- **Status (`StatusShape`):** colour is never the only signal:
  - Ready / sent: filled green dot
  - Away / waiting: blue-violet ring
  - Failed: red rotated diamond
  - Searching: dashed neutral ring
- **Menu bar glyph:** three states: idle and offline (`RamshaGlyph-idleTemplate`, `RamshaGlyph-offlineTemplate`), and sending (`RamshaGlyph-letterTemplate` + `RamshaGlyph-echoTemplate`), driven by active transfer and My Phone online state. macOS tints idle and offline; while sending, the ر keeps the menu bar's colour and only its echo turns `coral` and pulses.

## Type

SF Pro throughout for UI (`Font.brand…` in `Theme.swift`), semibold for names and titles, regular/medium for reading, nothing under 11 pt. **Readex Pro** (SIL OFL, bundled in `Resources/Fonts` via `Info.plist`) is reserved for brand moments only — the tour cover and step titles (`Font.brandDisplayFace(_:)`).

| Token | Size / weight | For |
|---|---|---|
| `.brandDisplayFace(_)` | Readex Pro semibold | Tour cover (34 pt) and step titles (22 pt) |
| `.brandDisplay` | 24 bold | Large display headings |
| `.brandTitle` | 20 semibold | Window and section titles |
| `.brandTitle3` | 17 semibold | Phone name on the ink card, sheet titles |
| `.brandHeadline` | 15 semibold | Card and pop-up titles, file names |
| `.brandBody` / `.brandBodyStrong` | 13 medium / semibold | Row titles, labels, controls / emphasised rows and small buttons |
| `.brandDetail` / `.brandDetailStrong` | 12 regular / semibold | Descriptions, status lines / links, status on the ink card |
| `.brandCaption` | 11 regular | Timestamps, metadata |
| `.brandEyebrow` | 11 semibold | Section labels and tags |

## Shape and spacing

- Corner radii (`RamshaMetrics` / `Brand.Radius`): `small` 6 (thumbnails, key caps), `row` 8 (menu rows), `cardRadius` / `group` 14 (ink card, grouped rows, file row), `panelRadius` / `dropAreaRadius` / `card` 18 (menu panel, drop area), `popUpRadius` 20 (receive pop-up), `windowRadius` / `bubbleRadius` / `hero` 26 (windows, send bubble).
- Even spacing grid (4, 6, 8, 10, 12, 14, 16, 20…). Menu rows are 30 pt tall; activity rows are 44 pt; progress bars are 6 pt.
- One layer of glass: the window is glass; lists inside it use `fill` with `edge`/`separator` hairlines, not glass per row.

## Motion

- **Sent:** green check springs in and confetti bursts once. **Searching:** radar pulse.
- **First launch (`WelcomeIntro.swift`):** click-through overlay over the desktop on a soft `glassTint` wash (`#FFF7F2` in light, `#22151B` in dark) with ink/cream line drawings of a Mac and phone, a coral dotted arc, three files flying across, the phone turning green with a check. The devices then fold into the Ramsha mark (ر, then its coral echo, written stroke by stroke), the wash clears completely, and only then the mark flies up and settles exactly on the menu bar icon (4.75 s, any key skips; replay from Settings).
- **Reduce Motion:** springs and transitions simplify, tour clips hold a still frame instead of autoplaying, and the welcome intro holds its finished frame briefly (2.0 s) instead of animating the beam and flying files.
