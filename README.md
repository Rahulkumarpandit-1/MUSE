<div align="center">

# MUSE

**Personal Music Streaming, Discovery & Background Audio Player**

[![Flutter](https://img.shields.io/badge/Flutter-3.44+-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/Dart-3.12+-0175C2?logo=dart&logoColor=white)](https://dart.dev)
[![Platform](https://img.shields.io/badge/Android-ARM64%20%7C%20ARMv7-3DDC84?logo=android&logoColor=white)](#download-apk)
[![Tests](https://img.shields.io/badge/Tests-73%20Passing-2EA043)](#verification)

Stream full-length songs in the background with Android lock-screen controls, explore live synced lyrics, tune into global radio, organize offline audio libraries, and personalize your feed without clutter.

[**Download `muse.apk` (Android ARM64 · ~25 MB)**](./muse.apk)

</div>

---

## Download APK

Pre-built release APK ready for Android (`arm64-v8a`, R8-minified & split-per-ABI):

| Build | File | Notes |
| --- | --- | --- |
| **Android Release (Recommended)** | [`muse.apk`](./muse.apk) | `arm64-v8a` release build with background playback, shrunk & optimized (~25 MB) |

> **Tip:** Enable **Install unknown apps** if sideloading directly on Android. For older 32-bit `armeabi-v7a` or `x86_64` devices, build with `flutter build apk --release --split-per-abi`.

---

## Key Features

- **Native Background Playback & Media Controls**
  - Resolves audio-only streams via `youtube_explode_dart` and plays through `just_audio` + `audio_service` (`MuseAudioHandler`) with full Android lock-screen controls, seekbar sync, headphone actions, and artwork notifications.
  - Seamless fallback to embedded playback when a stream is restricted.
- **Interest-Driven Home Discovery & Pull-to-Refresh**
  - Adapts recommendations dynamically from your liked tracks, play history, and searches using an on-device scoring engine (`LocalRecommendationEngine`) with strict artist diversity so one artist never crowds the feed.
  - Swipe down anywhere on Home to pull fresh mixes, charts, and Electro & Synth sets.
- **Infinite Queue & Interactive Queue Sheet**
  - Automatically appends a balanced, remix-filtered mix of same-artist and related tracks as you approach the end of the queue, or manually load more on scroll / button tap.
  - Drag-and-drop reordering, **Play Next**, **Add to Queue**, **Clear**, integrated volume/seekbar controls, and **Sleep Timer**.
- **Live Synced Lyrics**
  - Multi-provider fallback chain (**Embedded tags → LRCLIB → NetEase → Lyrist → lyrics.ovh**) with tap-to-seek timestamp jumping and full-screen mode.
- **Global Live Radio & Unified Search**
  - Zero-quota search fallback ensures search stays responsive even under YouTube Data API v3 rate limits.
  - Dedicated Radio Browser integration with country/genre filters and saveable stations.
- **Local Library, Playlists & Offline CC Downloads**
  - SQLite (`sqflite`) normalized library for liked tracks, playlists, followed artists, saved albums/stations, and play history.
  - On-device audio file/folder scanner (`audio_metadata_reader`) and offline downloads for Creative Commons / direct-audio sources (Audius, Jamendo).
- **Adaptive Obsidian Glass UI & Cloud Backup**
  - Multiple live-switchable accent palettes, 3-breakpoint responsive navigation shell (`app_shell.dart`), and optional Supabase REST library backup/restore.

---

## Tech Stack

| Layer | Implementation |
| --- | --- |
| **Framework** | Flutter 3.44+ · Dart 3.12+ |
| **State Management** | Flutter Riverpod (`Notifier` / `AsyncNotifier` + granular `.select()`) |
| **Navigation** | `go_router` (`StatefulShellRoute`) |
| **Audio Engine** | `just_audio`, `just_audio_media_kit`, `audio_service`, `audio_session` |
| **Stream Resolution** | `youtube_explode_dart` (with `youtube_player_iframe` fallback) |
| **Persistence** | `sqflite` / `sqflite_common_ffi`, `shared_preferences` |
| **Lyrics & Artwork** | `cached_network_image`, LRCLIB, NetEase, Lyrist, Cover Art Archive |
| **Cloud Sync** | Supabase REST API (optional) |

---

## Architecture

```text
lib/
├── main.dart                         # App entry point
├── app/                              # Bootstrap, MaterialApp & GoRouter shell
├── core/
│   ├── config/                       # Env (--dart-define) & local credential store
│   ├── network/                      # Cached HTTP client & rate limiter
│   ├── storage/                      # SQLite schema & local audio scanner store
│   └── theme/                        # Adaptive Obsidian Glass Material 3 tokens
├── data/
│   ├── models/                       # Canonical Track, Artist, Album, Lyrics, RadioStation
│   ├── providers/                    # YouTube (+ stream resolver), Radio Browser,
│   │                                 # Audius, Jamendo, MusicBrainz, Local & Lyrics
│   └── repositories/                 # UnifiedSearchRepository & LyricsRepository
├── features/
│   ├── home/                         # Personalized discovery & pull-to-refresh Home
│   ├── search/                       # Unified typo-tolerant Search & quick discovery
│   ├── player/                       # AudioEngine, MuseAudioHandler, Queue & Now Playing
│   ├── radio/                        # Global Internet Radio stations & mixes
│   ├── library/                      # Likes, History, Playlists, Local Music & Stations
│   ├── recommendations/              # Local taste profiling & mix builder
│   ├── downloads/                    # Direct-audio offline download manager
│   ├── sync/                         # Supabase library backup & JSON export/import
│   └── settings/                     # Themes, lyrics provider priority, sleep timer & keys
└── shared/widgets/                   # Glass containers, artwork cards, track actions
```

---

## Build & Run Locally

### Prerequisites

- **Flutter SDK** `>= 3.44.0`
- **Android SDK** `>= 36` (with Java 17+)
- **Windows desktop builds** (optional): Visual Studio with Desktop development with C++

### Commands

```bash
# 1. Clone the repository
git clone https://github.com/Rahulkumarpandit-1/MUSE.git
cd MUSE

# 2. Install packages
flutter pub get

# 3. Run on Android (or pass custom keys via --dart-define)
flutter run -d android

# 4. Run on Windows
flutter run -d windows

# 5. Build compact per-ABI release APKs (~22-26 MB each)
flutter build apk --release --split-per-abi
```

### Verification

```bash
dart format --output=none --set-exit-if-changed lib/ test/
dart analyze --fatal-infos
flutter test -j 1
```

---

## Optional Supabase Cloud Sync Schema

Configure credentials under **Settings → Cloud Sync & Backup**:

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

---

<div align="center">
  Built with Flutter by <a href="https://github.com/Rahulkumarpandit-1">Rahul Kumar</a>
</div>
