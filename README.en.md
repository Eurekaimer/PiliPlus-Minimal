# PiliPlus Minimal

[中文](README.md) | English

**A minimalist, desktop-focused fork of [PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus) for Linux / Wayland.**

> The internal Dart package name remains `PiliPlus` to ease upstream merges. The Linux binary (`piliplus-minimal`), Application ID (`icu.eurekaimer.PiliPlusMinimal`), MPRIS name, and XDG data/cache/log paths are fully isolated so it coexists cleanly with upstream PiliPlus without touching existing credentials or databases.

---

## Performance vs Official PiliPlus

Measured on the same machine (CachyOS / niri Wayland, Intel Raptor Lake-P + Iris Xe VA-API, 16 GiB RAM, Flutter 3.50.4 Release, isolated XDG dirs, guest mode, 956px width) against unmodified upstream (`efea12f90`):

![PiliPlus vs PiliPlus Minimal Performance Comparison](docs/performance_comparison.png)

| Metric | Official PiliPlus | PiliPlus Minimal | Delta |
|---|---:|---:|---:|
| Release Build Time (cgroup `-j1`) | 131 s | **94 s** | **-28.2%** |
| Build Peak Memory (`memory.peak`) | 2,667 MiB | **2,441 MiB** | **-8.5%** |
| `libapp.so` (Dart AOT) | 25.84 MiB | **24.24 MiB** | **-6.2%** |
| Release Bundle Size | 48.28 MiB | **46.67 MiB** | **-3.3%** |
| Cold Start (First Mapped Window) | 770 ms | **657 ms** (warm: 534 ms) | **-14.7%** |
| Idle CPU (t = 16.7 s) | 12.8% | **6.5%** | **-49.2%** |
| Home Feed Loaded (RSS / PSS) | 422.7 / 291.7 MiB | **319.1 / 192.2 MiB** | **-34.1% PSS** |
| Video Playing (VA-API, RSS / PSS) | 506.1 / 370.9 MiB | **440.6 / 297.8 MiB** | **-19.7% PSS** |
| Fullscreen (`1920×1200`, RSS / PSS) | 498.2 / 363.0 MiB | **440.1 / 295.3 MiB** | **-18.6% PSS** |
| Settled After 2nd Video (RSS / PSS) | 480.1 / 343.0 MiB | **414.7 / 272.0 MiB** | **-20.7% PSS** |

See [docs/PERFORMANCE.md](docs/PERFORMANCE.md) for full details and [docs/UPSTREAM.md](docs/UPSTREAM.md) for upstream sync guidelines.

---

## Features & Scope

- **Kept**: Recommendations (App / Web / Desktop), Following Dynamics, Watch Later, Favorites, History, Search (embedded in left pane for videos, live rooms, bangumi & uploaders), Uploader Spaces, PGC/Bangumi detail & playback, Danmaku, Subtitles, Comments, `media_kit`/`mpv` playback (`hwdec=auto`), QR/account login & switching, **left-right split-screen playback** (watch video or live stream on the right while browsing/searching uninterrupted on the left), streamlined Vim keyboard navigation, and minimal settings.
- **Removed (82 files + 3 direct deps)**: Hot, Popular Series/Precious, Rankings, Live browse/area/search tabs, standalone PGC browse tabs, Whispers/Message Center, Bubble pages, and dead routes/widgets; removed `flutter_sortable_wrap`, `json_annotation`, and `package_info_plus` direct dependencies.
- **Hidden only (shared internals kept)**: Offline downloads/cache entrypoints, live room / hot-search / DLNA shared modules, and Linux auto-update / unread polling.
- **Recommendation Pipeline**: Defaults to App source + `filtered` mode; supports `original` / `filtered` / `enhanced` modes, live/ad/watched/keyword/safe-regex/UID/category/duration filtering, viewport-visible deduplication (session / 24h / 7d, isolated per account), optional deterministic local reranking, explicit-only server dislike, and credential-free JSON import/export.

---

## Build, Install & Uninstall (Linux x86-64)

```sh
./scripts/build_linux.sh              # Resource-limited Release build (3G/4G cgroup, 150% CPU, -j1)
./scripts/install_linux.sh            # User-level atomic install to ~/.local/{opt,bin,share}
~/.local/bin/piliplus-minimal         # Or launch "PiliPlus Minimal" in Noctalia
./scripts/uninstall_linux.sh          # Remove app & desktop entry, keep user data
./scripts/uninstall_linux.sh --purge  # Also remove this fork's XDG data & cache dirs
```

---

## Keyboard Shortcuts

Single-letter shortcuts are disabled while a text field is focused or during IME composition.

| Context | Keys |
|---|---|
| Global | `/` or `Ctrl+K` search; `Ctrl+\` toggle split-screen; `Ctrl+,` settings; `Tab` / `Shift+Tab` cycle Vim zone (`scroll` / `cards` / `sidebar` / `player`); `Esc` / `Alt+Left` exit fullscreen / exit select / back |
| Vim Scroll (default, all pages) | `j` / `k` (hold supported) smooth scroll; `Ctrl+D` / `Ctrl+U` half-page; `g g` top; `Shift+G` bottom; `r` refresh |
| Vim Select (`Tab` -> `cards`/`sidebar`) | `j` / `k` / `h` / `l` or Arrow keys move highlight; `Enter` open; `w` watch later; `Esc` back to scroll |
| Player (Video & Live) | `Shift+W`, `F12`, `f` fullscreen; `Esc` exit fullscreen/PiP; `Space` play/pause; `m` mute; `d` danmaku; `Left`/`Right` seek; `Up`/`Down` volume |

---

## Credits & License

Forked from [PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus) (building on [PiliPalaX](https://github.com/orz12/PiliPalaX) and [PiliPala](https://github.com/guozhigq/pilipala)). Thanks to [bilibili-API-collect](https://github.com/SocialSisterYi/bilibili-API-collect), [flutter_meedu_videoplayer](https://github.com/zezo357/flutter_meedu_videoplayer), [media-kit](https://github.com/media-kit/media-kit), and [dio](https://github.com/cfug/dio). Licensed under [GNU GPL v3](LICENSE).

Upstream disclaimer: PiliPlus is a personal project developed for educational purposes, intended only for learning and testing. Please delete it within 24 hours of downloading. All APIs used were collected from the official website. This project does not provide any cracked content.
