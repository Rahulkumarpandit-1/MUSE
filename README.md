# MUSE — Personal Music Streaming & Discovery

A personal music streaming and discovery application built with Flutter,
inspired by modern music players but with its own identity and a focus
on intelligent discovery and personalized listening.

> **Status: Phase 10 — Cloud Sync, Library Backup & Final Optimization** ✅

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
| Cloud sync        | Supabase REST API (optional — Phase 10, zero added deps) |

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
│   │   ├── data/                # Global English Pop & R&B Home catalog
│   │   └── presentation/        # Home screen, live discovery controller & filter state
│   ├── indie/
│   │   └── presentation/        # Dedicated Jamendo Indie & Creative Commons screen
│   ├── search/presentation/     # Unified search UI, quota guard & debounced state
│   ├── radio/
│   │   ├── data/                # RadioDiscoveryService (Radio Browser + Artist Radio)
│   │   ├── domain/              # RadioMode, RadioDiscoveryPresets, GeneratedRadioMix
│   │   └── presentation/        # RadioController & interactive RadioScreen
│   ├── library/
│   │   ├── data/                # LibraryRepository (normalized SQLite queries)
│   │   ├── domain/              # Playlist, history, saved album/artist/station models
│   │   └── presentation/        # LibraryController, LibraryScreen & collection views
│   ├── player/
│   │   ├── data/                # AudioEngine + MuseAudioHandler (just_audio & audio_service)
│   │   ├── domain/              # PlayableItem, PlayerState, MuseRepeatMode
│   │   └── presentation/        # PlayerNotifier, NowPlayingScreen & Queue sheet
│   ├── playlists/presentation/  # Playlist dialogs, add-to-playlist sheet & PlaylistDetailScreen
│   ├── artists/presentation/    # Full artist profiles, discography & stations
│   ├── albums/presentation/     # Album detail sheet & full tracklist playback
│   ├── downloads/               # Offline CC/direct-audio downloads & viewer
│   ├── recommendations/
│   │   ├── data/                # LocalRecommendationEngine (zero-cost content scoring)
│   │   ├── domain/              # UserTasteProfile, RecommendedTrack, RecommendationMix
│   │   └── presentation/        # Reactive recommendationsProvider & Riverpod integration
│   ├── sync/                    # Optional Supabase REST cloud sync & JSON library backup
│   └── settings/presentation/   # Settings screen, API key & cloud sync configuration
├── data/
│   ├── models/                  # Track, Artist, Album, RadioStation, Lyrics, SearchQuery
│   ├── repositories/            # UnifiedSearchRepository & LyricsRepository
│   ├── providers/               # Apple iTunes, Deezer, YouTube, Radio Browser, MusicBrainz + CAA, Jamendo, Local & Lyrics adapters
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

# Apple iTunes, Deezer, Radio Browser, MusicBrainz + Cover Art Archive, and Lyrics work without any API key!
# Optional YouTube Data API v3 key (or Jamendo Client ID) can be added in Settings at runtime or passed via --dart-define:
flutter run -d android --dart-define=YOUTUBE_API_KEY=your_key --dart-define=JAMENDO_CLIENT_ID=your_id

# Run on Windows (requires Visual Studio with C++ workload)
flutter run -d windows
```

### Optional Cloud Sync (Supabase SQL Setup)

In **Settings → Cloud Sync & Backup**, you can also copy the SQL schema in one click or run it in your Supabase SQL Editor:

```sql
CREATE TABLE IF NOT EXISTS library_backups (
  id uuid DEFAULT gen_random_uuid() PRIMARY KEY,
  user_id uuid REFERENCES auth.users(id) ON DELETE CASCADE NOT NULL,
  backup_data jsonb NOT NULL,
  backup_version text NOT NULL DEFAULT '1',
  device_name text DEFAULT 'MUSE',
  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now()
);
ALTER TABLE library_backups ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Users manage own backups" ON library_backups
  FOR ALL USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);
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
| 7     | Radio & discovery | ✅ Complete |
| 8     | Local recommendation engine + Electro & habit discovery | ✅ Complete |
| 9     | Obsidian Glass UI, Artist profiles, Infinite Queue & Offline Downloads | ✅ Complete |
| 10    | Supabase cloud sync, library backup & final optimization | ✅ Complete |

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
| Apple iTunes | Global mainstream singer search, Top Charts, 600×600 covers & 30s AAC previews | Free, no key required (Live) |
| Deezer | Additional mainstream singer search & 30s MP3 previews where regionally available | Free, no key required (Live) |
| YouTube | Optional Data API v3 full music videos & embedded playback | Free Google Cloud API key (optional) |
| Radio Browser | Global live internet radio stations & mood streams | Free, no key required (Live) |
| MusicBrainz + Cover Art Archive | Rate-limited (1 req/s) artist/album metadata + official front artwork | Free, no key required (Live) |
| Jamendo (Indie & CC) | Dedicated Creative Commons section (`/library/indie`, separated from main Home) | Optional `client_id` |
| Local files | Audio file & folder import + ID3/Vorbis metadata | On-device (Live) |
| Lyrics (3-Stage Chain) | Embedded tags → LRCLIB (synced/plain) → lyrics.ovh fallback | Free, no key required (Live) |

## License

Private project — not published to pub.dev.

## Notes

- Never extracts protected audio streams or bypasses access controls.
- Respects provider terms, branding requirements and API rate limits.
- API keys must be stored in environment configuration, never in source control.
