import 'package:classipod/core/constants/app_palette.dart';
import 'package:classipod/core/constants/assets.dart';
import 'package:classipod/core/extensions/build_context_extensions.dart';
import 'package:classipod/core/services/media_cache.dart';
import 'package:classipod/core/widgets/cover_flip_shuttle.dart';
import 'package:classipod/features/music/album/models/album_model.dart';
import 'package:flutter/cupertino.dart';

class AlbumListTile extends StatelessWidget {
  final AlbumModel albumDetails;
  final bool isSelected;
  final bool showArtistName;
  final bool isAllSongsAlbum;
  final bool isCoverFlowFavorite;
  final String? heroTag;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const AlbumListTile({
    super.key,
    required this.albumDetails,
    required this.isSelected,
    this.isAllSongsAlbum = false,
    this.isCoverFlowFavorite = false,
    this.heroTag,
    this.showArtistName = true,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final decodeWidth = (54 * MediaQuery.devicePixelRatioOf(context)).round();
    final isDarkTheme =
        CupertinoTheme.of(context).brightness == Brightness.dark;
    final borderColor = isDarkTheme
        ? AppPalette.darkListTileBorderColor
        : AppPalette.lightListTileBorderColor;
    final Border? tileBorder = isSelected
        ? null
        : Border(bottom: BorderSide(color: borderColor));

    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: SizedBox(
        height: 54,
        width: double.infinity,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: tileBorder,
            gradient: isSelected
                ? const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      AppPalette.selectedTileGradientColor1,
                      AppPalette.selectedTileGradientColor2,
                    ],
                  )
                : null,
          ),
          child: Row(
            children: [
              if (isAllSongsAlbum)
                const SizedBox(
                  height: 54,
                  width: 54,
                  child: ColoredBox(
                    color: CupertinoColors.black,
                    child: Center(
                      child: Icon(
                        CupertinoIcons.music_note_2,
                        size: 40,
                        color: AppPalette.selectedTileGradientColor2,
                      ),
                    ),
                  ),
                ),
              if (!isAllSongsAlbum)
                Hero(
                  tag:
                      heroTag ??
                      '${albumDetails.albumName}-${albumDetails.albumArtistName}',
                  flightShuttleBuilder: coverFlipShuttleBuilder,
                  child: Image(
                    image: coverArtProvider(
                      path: albumDetails.albumArtPath,
                      isOnDevice: albumDetails.isOnDevice(),
                      decodeWidth: decodeWidth,
                    ),
                    errorBuilder: (_, _, _) => Image.asset(
                      Assets.defaultAlbumCoverImage,
                      fit: BoxFit.cover,
                      height: 54,
                      width: 54,
                      cacheWidth: decodeWidth,
                      cacheHeight: decodeWidth,
                    ),
                    height: 54,
                    width: 54,
                    fit: BoxFit.cover,
                  ),
                ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      albumDetails.albumName,
                      style: CupertinoTheme.of(context).textTheme.textStyle
                          .copyWith(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: isSelected
                                ? context.appInverseTextColor
                                : context.appPrimaryTextColor,
                          ),
                      maxLines: 1,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      showArtistName
                          ? albumDetails.albumArtistName
                          : context.localization.nSongs(
                              albumDetails.albumSongs.length,
                            ),
                      style: CupertinoTheme.of(context).textTheme.textStyle
                          .copyWith(
                            color: isSelected
                                ? context.appInverseTextColor
                                : context.appSecondaryTextColor,
                          ),
                      maxLines: 1,
                    ),
                  ],
                ),
              ),
              if (isCoverFlowFavorite)
                Icon(
                  CupertinoIcons.star_fill,
                  size: 16,
                  color: isSelected
                      ? context.appInverseTextColor
                      : AppPalette.selectedTileGradientColor2,
                ),
              if (isSelected)
                Icon(
                  CupertinoIcons.right_chevron,
                  color: context.appInverseTextColor,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
