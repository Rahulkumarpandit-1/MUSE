import 'package:go_router/go_router.dart';

import '../core/constants/app_constants.dart';
import '../features/downloads/presentation/downloads_screen.dart';
import '../features/home/presentation/home_screen.dart';
import '../features/indie/presentation/indie_cc_screen.dart';
import '../features/library/presentation/library_collections_screens.dart';
import '../features/library/presentation/library_screen.dart';
import '../features/player/presentation/now_playing_screen.dart';
import '../features/playlists/presentation/playlist_detail_screen.dart';
import '../features/radio/presentation/radio_screen.dart';
import '../features/search/presentation/search_screen.dart';
import '../features/settings/presentation/settings_screen.dart';
import '../shared/widgets/app_shell.dart';

/// Creates the central [GoRouter] configuration.
///
/// Uses [StatefulShellRoute] so that each primary tab preserves its own
/// navigation stack across tab switches, with a full-screen `/now-playing`
/// route above the shell.
GoRouter createRouter() {
  return GoRouter(
    initialLocation: RoutePaths.home,
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return AppShell(navigationShell: navigationShell);
        },
        branches: [
          // ── Home ────────────────────────────────────────
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RoutePaths.home,
                name: RouteNames.home,
                builder: (context, state) => const HomeScreen(),
                routes: [
                  GoRoute(
                    path: 'settings',
                    name: RouteNames.settings,
                    builder: (context, state) => const SettingsScreen(),
                  ),
                ],
              ),
            ],
          ),

          // ── Search ──────────────────────────────────────
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RoutePaths.search,
                name: RouteNames.search,
                builder: (context, state) => const SearchScreen(),
              ),
            ],
          ),

          // ── Radio ───────────────────────────────────────
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RoutePaths.radio,
                name: RouteNames.radio,
                builder: (context, state) => const RadioScreen(),
              ),
            ],
          ),

          // ── Library ─────────────────────────────────────
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: RoutePaths.library_,
                name: RouteNames.library_,
                builder: (context, state) => const LibraryScreen(),
                routes: [
                  GoRoute(
                    path: 'liked',
                    name: RouteNames.libraryLiked,
                    builder: (context, state) => const LikedTracksScreen(),
                  ),
                  GoRoute(
                    path: 'albums',
                    name: RouteNames.libraryAlbums,
                    builder: (context, state) => const SavedAlbumsScreen(),
                  ),
                  GoRoute(
                    path: 'artists',
                    name: RouteNames.libraryArtists,
                    builder: (context, state) => const FollowedArtistsScreen(),
                  ),
                  GoRoute(
                    path: 'history',
                    name: RouteNames.libraryHistory,
                    builder: (context, state) => const ListeningHistoryScreen(),
                  ),
                  GoRoute(
                    path: 'stations',
                    name: RouteNames.libraryStations,
                    builder: (context, state) => const SavedStationsScreen(),
                  ),
                  GoRoute(
                    path: 'downloads',
                    name: RouteNames.libraryDownloads,
                    builder: (context, state) => const DownloadsScreen(),
                  ),
                  GoRoute(
                    path: 'indie',
                    name: RouteNames.libraryIndie,
                    builder: (context, state) => const IndieCcScreen(),
                  ),
                  GoRoute(
                    path: 'playlist/:id',
                    name: RouteNames.playlistDetail,
                    builder: (context, state) => PlaylistDetailScreen(
                      playlistId: state.pathParameters['id']!,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: RoutePaths.nowPlaying,
        name: RouteNames.nowPlaying,
        builder: (context, state) => const NowPlayingScreen(),
      ),
    ],
  );
}
