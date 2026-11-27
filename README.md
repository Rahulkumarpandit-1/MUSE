# MUSE — Personal Music Streaming & Discovery

A personal music streaming and discovery application built with Flutter,
inspired by modern music players but with its own identity and a focus
on intelligent discovery and personalized listening.

> **Status: Phase 6 — Library, Favorites, Playlists & SQLite Persistence** ✅

---

## Supported Platforms

| Platform | Status |
| -------- | ------ |
| Android  | 🟢 Targeted |
| Windows  | 🟡 Code ready (requires Visual Studio with C++ workload) |
| iOS      | 🔵 Architecturally portable (not yet enabled) |
| macOS    | 🔵 Architecturally portable (not yet enabled) |

## Tech Stack

| Layer             | Technology                        |
| ----------------- | --------------------------------- |
| Framework         | Flutter 3.44.4                    |
| Language          | Dart 3.12.2                       |
| State management  | Riverpod                          |
| Navigation        | GoRouter (StatefulShellRoute)     |
| Design system     | Material 3 — custom MUSE theme    |
| Typography        | Google Fonts (Poppins + Inter)    |
| Audio playback    | `just_audio` + `just_audio_media_kit` (`media_kit_libs_windows_audio`) |
| Background audio  | `audio_service` + `audio_session` (Android notification & lock screen) |
| YouTube embed     | `youtube_player_iframe` (mobile/macOS) + `url_launcher` (Windows fallback) |
| Networking        | `http` (cached, rate-limited JSON client) |
| Local audio tags  | `file_picker` + `audio_metadata_reader` + `path` |
| Settings storage  | `shared_preferences` (search history, config & local index) |
| Local persistence | `sqflite` (Android) + `sqflite_common_ffi` (Windows/desktop) + `path_provider` |
| Cloud sync        | Supabase (optional, planned — Phase 9) |

## Project Architecture

```
lib/
├── main.dart                    # Entry point
├── app/
│   ├── app.dart                 # Root MaterialApp
│   ├── bootstrap.dart           # Pre-frame initialization
│   └── router.dart              # GoRouter configuration
├── core/
│   ├── config/                  # Env (--dart-define) & local API config
│   ├── constants/               # App-wide constants
│   ├── errors/                  # Sealed AppFailure error hierarchy
│   ├── network/                 # Cached HTTP client & MusicBrainz RateLimiter
│   ├── storage/                 # MuseDatabase (SQLite), SearchHistoryStore & LocalLibraryStore
│   ├── theme/                   # Design system
│   │   ├── muse_colors.dart     # Color palette
│   │   ├── muse_spacing.dart    # Spacing & sizing tokens
│   │   ├── muse_theme.dart      # ThemeData assembly
│   │   ├── muse_typography.dart # Type scale
│   │   └── theme.dart           # Barrel export
│   └── utils/                   # General helpers
├── features/
│   ├── home/
│   │   ├── data/                # Phase 2 isolated mock Home catalog
│   │   └── presentation/        # Home screen & filter state
│   ├── search/presentation/     # Unified search UI & debounced state
│   ├── radio/presentation/      # Radio screen
│   ├── library/
│   │   ├── data/                # LibraryRepository (normalized SQLite queries)
│   │   ├── domain/              # Playlist, history, saved album/artist/station models
│   │   └── presentation/        # LibraryController, LibraryScreen & collection views
│   ├── player/
│   │   ├── data/                # AudioEngine + MuseAudioHandler (just_audio & audio_service)
│   │   ├── domain/              # PlayableItem, PlayerState, MuseRepeatMode
│   │   └── presentation/        # PlayerNotifier, NowPlayingScreen & Queue sheet
│   ├── playlists/presentation/  # Playlist dialogs, add-to-playlist sheet & PlaylistDetailScreen
│   ├── artists/presentation/    # Artist detail sheet & follow actions
│   ├── albums/presentation/     # Album detail sheet & save actions
│   ├── recommendations/         # Recommendation engine (Phase 8)
│   └── settings/presentation/   # Settings screen & API key configuration
├── data/
│   ├── models/                  # Track, Artist, Album, RadioStation, Lyrics, SearchQuery
│   ├── repositories/            # UnifiedSearchRepository & LyricsRepository
│   ├── providers/               # Radio Browser, MusicBrainz, Jamendo, YouTube, Local & Lyrics adapters
│   └── services/                # App services
└── shared/
    ├── state/                   # App providers & config/local library notifiers
    └── widgets/                 # Reusable UI components
        ├── app_shell.dart       # 3-breakpoint responsive navigation shell
        ├── lyrics_sheet.dart    # Multi-provider lyrics viewer (synced/plain)
        ├── media_card.dart      # Album/mix/artist discovery cards
        ├── muse_artwork.dart    # Network + procedural fallback artwork
        ├── player_bar.dart      # Persistent bottom player & mini-player
        ├── section_header.dart  # Section title headers
        ├── source_badge.dart    # Provider/availability pill
        └── track_list_tile.dart # Track rows with source, lyrics & duration
```

## Getting Started

### Prerequisites

- Flutter ≥ 3.44.0
- Android SDK 36+ (with accepted licenses)
- **Windows builds**: Visual Studio with "Desktop development with C++" workload

### Setup

```bash
# Clone or navigate to the project
cd MUSE

# Get dependencies
flutter pub get

# Accept Android licenses (if not already)
flutter doctor --android-licenses

# Optional API keys at build/run time (never committed to source control)
flutter run -d android --dart-define=JAMENDO_CLIENT_ID=your_id --dart-define=YOUTUBE_API_KEY=your_key

# Run on Windows (requires Visual Studio with C++ workload)
flutter run -d windows
```

### Analysis, Formatting & Tests

```bash
dart analyze
dart format lib/ test/
flutter test
```

## Development Phases

| Phase | Description | Status |
| ----- | ----------- | ------ |
| 1     | Project setup, architecture & theme | ✅ Complete |
| 2     | Responsive navigation & home UI with mock data | ✅ Complete |
| 3     | Music data models, provider interfaces & unified search | ✅ Complete |
| 4     | Provider integrations + multi-provider lyrics fallback | ✅ Complete |
| 5     | Music player & playback state management | ✅ Complete |
| 6     | Library, favorites, playlists & history | ✅ Complete |
| 7     | Radio & discovery | 🔲 Next |
| 8     | Recommendation engine | 🔲 |
| 9     | Optional Supabase synchronization | 🔲 |
| 10    | Testing, optimization & final polish | 🔲 |

## Design System

MUSE uses a fully custom dark theme built on Material 3:

- **Background**: dark charcoal (#0D0D0F)
- **Primary accent**: warm amber/gold (#E8A948)
- **Secondary accent**: cool teal (#5BC5A7)
- **Tertiary accent**: soft lavender (#9B8FD4)
- **Headings**: Poppins
- **Body text**: Inter
- **Spacing**: 4px grid system

## Music & Lyrics Providers

| Provider | Purpose | Auth / Status |
| -------- | ------- | ------------- |
| Radio Browser | Internet radio discovery | Free, no key required (Live) |
| MusicBrainz | Rate-limited (1 req/s) artist/album metadata | Free, no key required (Live) |
| Jamendo | Creative Commons music discovery & streams | Free `client_id` required |
| YouTube | Official Data API v3 search + embedded player metadata | Google Cloud API key required |
| Local files | Audio file & folder import + ID3/Vorbis metadata | On-device (Live) |
| Lyrics (3-Stage Chain) | Embedded tags → LRCLIB (synced/plain) → lyrics.ovh fallback | Free, no key required (Live) |

## License

Private project — not published to pub.dev.

## Notes

- Never extracts protected audio streams or bypasses access controls.
- Respects provider terms, branding requirements and API rate limits.
- API keys must be stored in environment configuration, never in source control.
