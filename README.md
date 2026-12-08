# GlimFilm

Kamera film iOS (SwiftUI + AVFoundation + Metal). Build via GitHub Actions, install via TrollStore.

- Push ke GitHub → tab Actions → download artifact `GlimFilm` → `GlimFilm.tipa`
- Buka di TrollStore → Install

Efek (per foto, Sources/Film.metal): linear-space optik (softness, halation, bloom, chromatic aberration), exposure, white balance, highlight roll-off, tone curve + black point, HSL mixer + vibrance, split tone, fade, vignette, grain (ukuran campur, per-channel, ikut luminance), light leak, debu. Preset di Sources/Presets.swift (Gold 200, Portra Soft, Superia 400 diambil dari artikel).
