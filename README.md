# OEP — Open Edition Package

**One file for a whole release: the film or series, its extras, menus, subtitles and documents. Plays anywhere, opens in 30 years.**

OEP is an open format for what DVDs and Blu-rays used to give us (motion menus, behind-the-scenes, deleted scenes, commentaries, galleries, scene selection) without the disc. It is a successor to iTunes Extras, built from formats every system already reads: a stored ZIP, MP4, JSON, PNG and WebVTT.

This repository holds:

| Part | What it is |
| --- | --- |
| `Sources/OEPKit` | The format as a Swift library: manifest and navigation model, ZIP64 container reader and writer, validator, and the menu player logic every player shares. Foundation and CryptoKit only. |
| `Sources/OEPStudio` | **OEP Studio**, a Mac authoring app in the spirit of DVD Studio Pro, redesigned the way Final Cut Pro X redesigned FCP 7. |
| `Sources/oeptool` | `oeptool validate Film.oep`: a command-line validator and inspector. |
| `Tests/OEPKitTests` | Round-trip, validator and player tests. |

## OEP Studio

- **Workspace:** library sidebar, browser, live WYSIWYG menu viewer, inspector and a motion timeline (intro, loop region, button reveal, music, exits).
- **Menus you can drag:** move and resize buttons in the viewer, with an 8-unit grid, safe areas and the remote's focus paths drawn as arrows. *Set remote focus automatically* works out up/down/left/right for you.
- **Motion templates and effects:** Dusk, Monolith, Paper Cut, Ink Wash, Split Screen, Archive Reel and Plain, each with colours, title font, push-in, particles and film grain. The same drawing code renders the preview and the final video, so what you see is what gets built.
- **Navigation map:** every screen as a card, every button wired to what it does, laid out by distance from Home.
- **Simulator:** plays the composed `navigation.json` through OEPKit's `MenuPlayer`, exactly as a player would. TV, Mac and headset views, a remote, keyboard control, player state and an event log. Titles really play.
- **Live validation:** every edit is checked against the spec: unreachable buttons, missing spoken labels, buttons outside the safe areas, dead links, unused titles.
- **Build:** renders menu loops to H.264, converts media that doesn't fit the profile, adds SHA-256 checksums and writes a 4 KB-aligned, stored ZIP64 `.oep`.
- **Package player:** open any `.oep` to play it and see its conformance report.

## Build it (no Xcode needed)

You need the Command Line Tools (`xcode-select --install`) and macOS 14 or later.

```bash
./build.sh              # build and install into /Applications (asks for an administrator)
./build.sh --no-install # build only: build/OEP Studio.app
./build.sh --test       # run the OEPKit tests
```

Every push to `main` is also built on GitHub's Mac runners; the DMG is attached to the workflow run.

## The format in one minute

```
Sweet.oep                 a ZIP, every entry stored, 4 KB aligned
├── mimetype              "application/vnd.oep+zip", first, no extra field
├── manifest.json         edition, titles, structure, every asset with size and SHA-256
├── navigation.json       screens, buttons, focus maps, actions — data only, no code
├── media/                MP4 (H.264/AAC in the Baseline profile)
├── menus/                rendered motion-menu loops
├── subtitles/            WebVTT
├── images/               poster, galleries
└── documents/            PDFs
```

The full specification (v0.1 draft) covers the content model, the navigation model, media profiles, immersive 360° video and spatial audio, layouts and localisation, versioning and conformance.

## Licence

Code: Apache License 2.0 (see `LICENSE`). Specification and schemas: CC BY 4.0.
