# Clicker — design

## The world: after hours

Clicker is used in a dark room, holding a phone at a TV that is the brightest
thing in the room. The interface is the room: deep plum-black, one warm tungsten
light, brass hairlines, paper-cream type, and a screen that glows.

The app should feel like a piece of home-cinema hardware, not a settings screen
with buttons. Physical metaphors are earned: keys sink, rockers have a seam, the
D-pad is a machined disc, the remote in the 3D scene has a real ring around OK.

What we avoid: neon-on-black, glassmorphism as decoration, gradient text, cards
inside cards, icon + heading + paragraph grids, and the same entrance animation
on every section.

## Tokens

All tokens live in `Clicker/DesignSystem/Tokens/Theme.swift`.

| Token | Value | Use |
| --- | --- | --- |
| `ink` | `#0B0710` | The room; screen background |
| `inkDeep` | `#070409` | Vignettes, launch, stage floor |
| `velvet` | `#17101F` | Cards and sheets |
| `velvetHi` | `#23182D` | Keys, chips, raised rows |
| `cream` | `#F6EFE4` | Primary text |
| `mist` | `#B8A9BC` | Secondary text, quiet icons |
| `dim` | `#7E7085` | Tertiary text, dividers |
| `gold` | `#E9B45C` | The one accent: active key, signal, tungsten |
| `goldDeep` | `#A9772C` | Gold gradients and pressed states |
| `signal` | `#7FE0BE` | A live connection |
| `alert` | `#FF9A86` | Errors and power |

Type: **New York** (`.serif`) for editorial moments — onboarding headlines,
section titles, the stage caption; **SF Pro** for UI and body; **SF Rounded**
with tabular digits for measurements and key glyphs. No fixed point sizes for
text; everything scales with Dynamic Type.

Spacing: 2, 4, 8, 12, 16, 24, 32, 44, 64. Radius: 10, 16, 22, 28, 36, 40
(stage). One radius per surface.

Motion: `press` (0.26 spring), `settle` (0.48), `reveal` (0.62), `ripple`
(0.62 ease-out), `breathe` (3.2 repeat). One authored moment per screen: the
stage pulse, the onboarding step, the ripple from a key. Reduce Motion swaps
travel for crossfade and stops the radar.

## Screens

**Onboarding** — three steps, one idea each: every screen, nothing leaves the
Wi-Fi, let us find the TV. The 3D set leads; copy sits beside it when the device
is open and below it when closed. The step lives in the model, so folding never
restarts the flow.

**Device list** — the 3D stage is the hero, then "Your TVs", then the two ways to
add one. The demo TV is always present and always labelled Demo, so the app has
something to show before any hardware is involved.

**Remote** — connection strip, D-pad, navigation row, volume/channel rockers,
playback, apps, text. The D-pad is the biggest thing on screen and the only
control a person should need without looking. On short viewports (iPhone Duo
open, landscape) it shrinks and the spacing tightens.

**TV health** — a measured dashboard, not a marketing one. A 270° signal gauge
from the average round trip, fastest/slowest, keys sent, a sparkline of the last
48 keys, and a session breakdown by command kind. Ping adds a real sample.

**Settings** — grouped panels, not a wall of switches: about, feel, how it works.

## iPhone Duo

- Closed: the device list is the app; the remote pushes on selection.
- Open: `NavigationSplitView` shows list and remote side by side. This is the
  list-detail pattern, and the system handles the fold between columns.
- Tabletop: `FoldInfo` reads the active division region. When the fold is wider
  than tall, the remote becomes two zones — status and apps above, controls
  below — with the split at the fold's mid-line.
- Book: the detail pane stays on one side of the fold; controls are never laid
  out on the curve.
- Every layout decision reads size class, available size or the division region.
  No `UIScreen.main`, no device-width tables, no orientation branches.
- Bars are system bars (`NavigationSplitView`, `toolbar`, `sheet`), so they go
  vertical where the system wants them and avoid the fold for free.

## Accessibility

- Every key has a spoken label; the D-pad is a container of labelled buttons.
- The stage and diagrams are single accessibility elements with descriptions.
- Reduce Motion: no ripple travel, no radar sweep, no moving dot; crossfades
  replace step transitions.
- Contrast: cream on velvet and gold on ink are above 4.5:1 for body text; mist
  is used for secondary text only, never for body copy on gold.
- Dynamic Type: all text uses relative styles; the remote controls are fixed-size
  physical keys, which is the right exception, and the labels remain readable.
