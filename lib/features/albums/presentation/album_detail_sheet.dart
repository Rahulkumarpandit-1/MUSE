import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/muse_colors.dart';
import '../../../core/theme/muse_spacing.dart';
import '../../../data/models/album.dart';
import '../../../shared/widgets/muse_artwork.dart';
import '../../../shared/widgets/source_badge.dart';
import '../../library/presentation/library_controller.dart';
import '../../search/presentation/search_providers.dart';

/// Displays album details with persistent Save/Unsave Album and search actions.
Future<void> showAlbumDetailSheet(BuildContext context, Album album) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: MuseColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(MuseSpacing.radiusXl),
      ),
    ),
    builder: (_) => _AlbumDetailSheet(album: album),
  );
}

class _AlbumDetailSheet extends ConsumerWidget {
  const _AlbumDetailSheet({required this.album});

  final Album album;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final snapshot = ref.watch(libraryControllerProvider).value;
    final isSaved = snapshot?.isAlbumSaved(album.id) ?? false;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(MuseSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                MuseArtwork(
                  size: 64,
                  accentColor: album.providerType.accentColor,
                  imageUrl: album.artworkUrl,
                  fallbackIcon: Icons.album_rounded,
                  borderRadius: MuseSpacing.borderRadiusMd,
                ),
                const SizedBox(width: MuseSpacing.lg),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        album.title,
                        style: textTheme.headlineSmall,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          album.artistName,
                          if (album.releaseYear != null) '${album.releaseYear}',
                          if (album.trackCount != null)
                            '${album.trackCount} tracks',
                        ].join(' · '),
                        style: textTheme.bodyMedium,
                      ),
                      const SizedBox(height: MuseSpacing.xs),
                      Wrap(
                        spacing: MuseSpacing.sm,
                        children: [
                          SourceBadge(
                            label: album.providerType.displayName,
                            accentColor: album.providerType.accentColor,
                            compact: true,
                          ),
                          SourceBadge(
                            label: album.availability.label,
                            accentColor: MuseColors.textSecondary,
                            compact: true,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: MuseSpacing.xl),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () async {
                      final saved = await ref
                          .read(libraryControllerProvider.notifier)
                          .toggleSaveAlbum(album);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context)
                          ..hideCurrentSnackBar()
                          ..showSnackBar(
                            SnackBar(
                              content: Text(
                                saved
                                    ? 'Saved "${album.title}" to Library.'
                                    : 'Removed "${album.title}" from Saved Albums.',
                              ),
                            ),
                          );
                      }
                    },
                    icon: Icon(
                      isSaved
                          ? Icons.bookmark_added_rounded
                          : Icons.bookmark_add_outlined,
                    ),
                    label: Text(isSaved ? 'Saved Album' : 'Save Album'),
                  ),
                ),
                const SizedBox(width: MuseSpacing.md),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.of(context).pop();
                      ref
                          .read(searchProvider.notifier)
                          .submitSearch('${album.title} ${album.artistName}');
                      context.go(RoutePaths.search);
                    },
                    icon: const Icon(Icons.search_rounded),
                    label: const Text('Find Tracks'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
