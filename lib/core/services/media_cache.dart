import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:classipod/core/constants/assets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

const neteaseImageHeaders = <String, String>{
  'Referer': 'https://music.163.com/',
  'User-Agent':
      'Mozilla/5.0 (Linux; Android 10; Classipod) '
      'AppleWebKit/537.36 Chrome/124.0.0.0 Mobile Safari/537.36',
};

class PersistentCoverCache {
  PersistentCoverCache._();

  static final CacheManager instance = CacheManager(
    Config(
      'classipod-cover-cache',
      stalePeriod: const Duration(days: 3650),
      maxNrOfCacheObjects: 10000,
    ),
  );
}

/// Buckets a cover's on-screen size into the decode width shared by the
/// screens that show the same artwork.
///
/// Cover Flow paints a cover at ~172 px and Now Playing at ~200 px. Rounding
/// both to the same 256 px bucket means the Hero transition between them
/// reuses one decoded image instead of decoding the same cover twice.
int coverDecodeWidth(double logicalSize, double devicePixelRatio) {
  final pixels = (logicalSize * devicePixelRatio).round();
  if (pixels <= 256) return 256;
  return ((pixels + 255) ~/ 256) * 256;
}

/// The cover-art provider every list row and cover screen should share.
///
/// NetEase's artwork CDN refuses requests without the referer, and its covers
/// are much larger than the 46–230 px boxes they end up in, so the decode size
/// is capped here. Two widgets asking for the same cover at the same size hit
/// one decoded image instead of decoding it twice.
ImageProvider<Object> coverArtProvider({
  String? path,
  bool isOnDevice = true,
  int? decodeWidth,
}) {
  final source = path;
  if (source == null || source.isEmpty) {
    return const AssetImage(Assets.defaultAlbumCoverImage);
  }
  if (isOnDevice) {
    final provider = FileImage(File(source));
    return decodeWidth == null
        ? provider
        : ResizeImage(provider, width: decodeWidth);
  }
  return CachedNetworkImageProvider(
    source,
    headers: neteaseImageHeaders,
    cacheManager: PersistentCoverCache.instance,
    maxWidth: decodeWidth,
  );
}
