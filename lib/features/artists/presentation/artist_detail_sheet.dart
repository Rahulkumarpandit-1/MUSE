import 'package:flutter/material.dart';

import '../../../data/models/artist.dart';
import 'artist_profile_screen.dart';

/// Opens the full Spotify/Apple Music-style Artist Profile page featuring
/// discography albums, all songs, follow toggle, and Artist Song Station.
Future<void> showArtistDetailSheet(BuildContext context, Artist artist) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => ArtistProfileScreen(artist: artist),
    ),
  );
}
