import 'package:classipod/core/providers/filtered_audio_files_provider.dart';
import 'package:classipod/features/music/album/models/album_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final albumDetailsProvider = Provider<List<AlbumModel>>((ref) {
  final List<AlbumModel> albumDetails = [];
  final metadataList = ref.watch(filteredAudioFilesProvider).value;
  if (metadataList == null) return albumDetails;

  // Hash lookup instead of a linear `contains`/`indexWhere` per song keeps
  // building a large local library linear rather than quadratic.
  final albumsByKey = <AlbumModel, AlbumModel>{};
  for (int i = 0; i < metadataList.length; i++) {
    final albumDetail = AlbumModel(
      albumName: metadataList[i].getAlbumName,
      albumArtPath: metadataList[i].thumbnailPath,
      albumArtistName: metadataList[i].getAlbumArtistName,
      albumSongs: [metadataList[i]],
    );

    final existing = albumsByKey[albumDetail];
    if (existing == null) {
      albumsByKey[albumDetail] = albumDetail;
      albumDetails.add(albumDetail);
    } else {
      existing.albumSongs.add(metadataList[i]);
    }
  }

  // Sort the album details by artist name, album name
  albumDetails.sort((a, b) {
    final artistCompare = a.albumArtistName.compareTo(b.albumArtistName);
    if (artistCompare != 0) return artistCompare;
    return a.albumName.compareTo(b.albumName);
  });

  // Sort the songs in each album by track number
  for (final album in albumDetails) {
    album.albumSongs.sort(
      (a, b) => a.getTrackNumber.compareTo(b.getTrackNumber),
    );
  }

  return albumDetails;
});
