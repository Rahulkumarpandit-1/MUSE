import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/muse_colors.dart';
import '../../../core/theme/muse_spacing.dart';
import '../../../data/models/artist.dart';
import '../../../shared/widgets/muse_artwork.dart';
import '../../../shared/widgets/source_badge.dart';
import '../../library/presentation/library_controller.dart';
import '../../radio/presentation/radio_controller.dart';
import '../../search/presentation/search_providers.dart';

/// Displays artist metadata with persistent Follow/Unfollow and search actions.
Future<void> showArtistDetailSheet(BuildContext context, Artist artist) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: MuseColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(MuseSpacing.radiusXl),
      ),
    ),
    builder: (_) => _ArtistDetailSheet(artist: artist),
  );
}

class _ArtistDetailSheet extends ConsumerWidget {
  const _ArtistDetailSheet({required this.artist});

  final Artist artist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final snapshot = ref.watch(libraryControllerProvider).value;
    final isFollowed = snapshot?.isArtistFollowed(artist.id) ?? false;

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
                  accentColor: artist.providerType.accentColor,
                  imageUrl: artist.artworkUrl,
                  monogram: artist.initials,
                  isCircular: true,
                ),
                const SizedBox(width: MuseSpacing.lg),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        artist.name,
                        style: textTheme.headlineSmall,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      if (artist.genres.isNotEmpty || artist.country != null)
                        Text(
                          [
                            ...artist.genres.take(2),
                            if (artist.country != null) artist.country!,
                          ].join(' · '),
                          style: textTheme.bodyMedium,
                        ),
                      if (artist.disambiguation != null)
                        Text(
                          artist.disambiguation!,
                          style: textTheme.bodySmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      const SizedBox(height: MuseSpacing.xs),
                      SourceBadge(
                        label: artist.providerType.displayName,
                        accentColor: artist.providerType.accentColor,
                        compact: true,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: MuseSpacing.xl),
            Wrap(
              spacing: MuseSpacing.md,
              runSpacing: MuseSpacing.sm,
              children: [
                ElevatedButton.icon(
                  onPressed: () async {
                    final followed = await ref
                        .read(libraryControllerProvider.notifier)
                        .toggleFollowArtist(artist);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context)
                        ..hideCurrentSnackBar()
                        ..showSnackBar(
                          SnackBar(
                            content: Text(
                              followed
                                  ? 'Following ${artist.name}.'
                                  : 'Unfollowed ${artist.name}.',
                            ),
                          ),
                        );
                    }
                  },
                  icon: Icon(
                    isFollowed
                        ? Icons.person_remove_outlined
                        : Icons.person_add_alt_1_rounded,
                  ),
                  label: Text(isFollowed ? 'Following' : 'Follow Artist'),
                ),
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.of(context).pop();
                    ref
                        .read(radioControllerProvider.notifier)
                        .startArtistRadio(
                          artist.name,
                          genres: artist.genres,
                          country: artist.country,
                        );
                    context.go(RoutePaths.radio);
                  },
                  icon: const Icon(Icons.radio_rounded),
                  label: const Text('Start Radio'),
                ),
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.of(context).pop();
                    ref.read(searchProvider.notifier).submitSearch(artist.name);
                    context.go(RoutePaths.search);
                  },
                  icon: const Icon(Icons.search_rounded),
                  label: const Text('Find Songs'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
