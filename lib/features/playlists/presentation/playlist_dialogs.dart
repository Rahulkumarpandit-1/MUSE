import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/muse_colors.dart';
import '../../../core/theme/muse_spacing.dart';
import '../../../data/models/track.dart';
import '../../library/domain/library_models.dart';
import '../../library/presentation/library_controller.dart';

/// Shows a modal dialog to create a new SQLite-persisted playlist.
Future<MusePlaylist?> showCreatePlaylistDialog(
  BuildContext context,
  WidgetRef ref,
) {
  return _showPlaylistFormDialog(
    context: context,
    title: 'New Playlist',
    confirmLabel: 'Create',
    onSubmit: (name, description) => ref
        .read(libraryControllerProvider.notifier)
        .createPlaylist(name: name, description: description),
  );
}

/// Shows a modal dialog to rename or update the description of [playlist].
Future<void> showEditPlaylistDialog(
  BuildContext context,
  WidgetRef ref,
  MusePlaylist playlist,
) {
  return _showPlaylistFormDialog(
    context: context,
    title: 'Edit Playlist',
    confirmLabel: 'Save',
    initialName: playlist.name,
    initialDescription: playlist.description,
    onSubmit: (name, description) async {
      await ref
          .read(libraryControllerProvider.notifier)
          .renamePlaylist(
            playlistId: playlist.id,
            name: name,
            description: description,
          );
      return null;
    },
  );
}

Future<MusePlaylist?> _showPlaylistFormDialog({
  required BuildContext context,
  required String title,
  required String confirmLabel,
  required Future<MusePlaylist?> Function(String name, String description)
  onSubmit,
  String initialName = '',
  String initialDescription = '',
}) async {
  final nameController = TextEditingController(text: initialName);
  final descController = TextEditingController(text: initialDescription);

  try {
    return await showDialog<MusePlaylist?>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: MuseColors.surface,
        title: Text(title),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Playlist name',
                  hintText: 'Late Night Coding',
                ),
              ),
              const SizedBox(height: MuseSpacing.md),
              TextField(
                controller: descController,
                maxLines: 2,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Description (optional)',
                  hintText: 'Ambient electronic & instrumental tracks',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(null),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              final cleanName = nameController.text.trim();
              if (cleanName.isEmpty) return;
              final result = await onSubmit(cleanName, descController.text);
              if (dialogContext.mounted) {
                Navigator.of(dialogContext).pop(result);
              }
            },
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
  } finally {
    nameController.dispose();
    descController.dispose();
  }
}

/// Opens a bottom sheet letting the user add [track] to any playlist or
/// create a brand new playlist on the spot.
Future<void> showAddToPlaylistSheet(BuildContext context, Track track) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: MuseColors.surface,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(MuseSpacing.radiusXl),
      ),
    ),
    builder: (_) => _AddToPlaylistSheet(track: track),
  );
}

class _AddToPlaylistSheet extends ConsumerWidget {
  const _AddToPlaylistSheet({required this.track});

  final Track track;

  Future<void> _addAndNotify(
    BuildContext context,
    WidgetRef ref,
    MusePlaylist playlist,
  ) async {
    final added = await ref
        .read(libraryControllerProvider.notifier)
        .addTrackToPlaylist(playlistId: playlist.id, track: track);
    if (!context.mounted) return;
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            added
                ? 'Added "${track.title}" to "${playlist.name}".'
                : '"${track.title}" is already in "${playlist.name}".',
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncLib = ref.watch(libraryControllerProvider);
    final playlists = asyncLib.value?.playlists ?? const <MusePlaylist>[];
    final textTheme = Theme.of(context).textTheme;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          MuseSpacing.lg,
          MuseSpacing.md,
          MuseSpacing.lg,
          MuseSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: const BoxDecoration(
                  color: MuseColors.surfaceHighlight,
                  borderRadius: MuseSpacing.borderRadiusRound,
                ),
              ),
            ),
            const SizedBox(height: MuseSpacing.lg),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Add to Playlist', style: textTheme.headlineSmall),
                      Text(
                        '${track.title} · ${track.artistName}',
                        style: textTheme.bodySmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                TextButton.icon(
                  onPressed: () async {
                    final created = await showCreatePlaylistDialog(
                      context,
                      ref,
                    );
                    if (created != null && context.mounted) {
                      await _addAndNotify(context, ref, created);
                    }
                  },
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('New Playlist'),
                ),
              ],
            ),
            const SizedBox(height: MuseSpacing.sm),
            const Divider(),
            if (asyncLib.isLoading && asyncLib.value == null)
              const Padding(
                padding: EdgeInsets.all(MuseSpacing.xxl),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (playlists.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: MuseSpacing.xxl),
                child: Center(
                  child: Column(
                    children: [
                      const Icon(
                        Icons.playlist_add_rounded,
                        size: 42,
                        color: MuseColors.textTertiary,
                      ),
                      const SizedBox(height: MuseSpacing.sm),
                      Text(
                        'Create your first playlist to organize tracks.',
                        style: textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: playlists.length,
                  itemBuilder: (_, i) {
                    final pl = playlists[i];
                    return Padding(
                      padding: const EdgeInsets.only(top: MuseSpacing.xs),
                      child: Material(
                        color: MuseColors.surfaceVariant,
                        shape: const RoundedRectangleBorder(
                          borderRadius: MuseSpacing.borderRadiusMd,
                          side: BorderSide(color: MuseColors.borderSubtle),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          leading: const Icon(
                            Icons.queue_music_rounded,
                            color: MuseColors.primary,
                          ),
                          title: Text(pl.name, style: textTheme.titleSmall),
                          subtitle: Text(
                            '${pl.trackCount} track(s)',
                            style: textTheme.bodySmall,
                          ),
                          trailing: const Icon(
                            Icons.add_circle_outline_rounded,
                            color: MuseColors.textSecondary,
                          ),
                          onTap: () => _addAndNotify(context, ref, pl),
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
