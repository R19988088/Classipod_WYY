import 'dart:async';

import 'package:classipod/core/navigation/routes.dart';
import 'package:classipod/core/services/media_cache.dart';
import 'package:classipod/core/widgets/empty_state_widget.dart';
import 'package:classipod/features/custom_screen_elements/custom_page_screen.dart';
import 'package:classipod/features/music/cover_flow/controllers/cover_flow_favorites_controller.dart';
import 'package:classipod/features/music/cover_flow/models/cover_flow_album.dart';
import 'package:classipod/features/netease/models/netease_models.dart';
import 'package:classipod/features/netease/services/netease_service.dart';
import 'package:classipod/features/now_playing/widgets/album_reflective_art.dart';
import 'package:classipod/features/settings/controller/settings_preferences_controller.dart';
import 'package:classipod/features/settings/models/music_source.dart';
import 'package:classipod/features/status_bar/widgets/status_bar.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class CoverFlowScreen extends ConsumerStatefulWidget {
  const CoverFlowScreen({super.key});

  @override
  ConsumerState createState() => _CoverFlowScreenState();
}

class _CoverFlowScreenState extends ConsumerState<CoverFlowScreen>
    with CustomPageScreen {
  int _wheelTarget = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_hydrateNeteaseCovers());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_precacheNeighborCovers(0));
    });
  }

  /// Warms the decoded artwork of the covers around [index] so a swipe lands
  /// on a page whose mirror is already painted instead of a blank cover.
  Future<void> _precacheNeighborCovers(int index) async {
    final albums = displayItems;
    if (albums.isEmpty) return;
    final decodeWidth = coverDecodeWidth(
      // The page is height-limited by the 230 px stage, reflection included.
      230 / (1 + 1 / 3),
      MediaQuery.devicePixelRatioOf(context),
    );
    for (var distance = 1; distance <= 2; distance++) {
      for (final neighbor in [index + distance, index - distance]) {
        if (neighbor < 0 || neighbor >= albums.length) continue;
        final album = albums[neighbor];
        if (album.source == CoverFlowAlbumSource.local) continue;
        final cover = album.coverUri;
        if (cover == null || cover.isEmpty) continue;
        unawaited(
          precacheImage(
            coverArtProvider(
              path: cover,
              isOnDevice: false,
              decodeWidth: decodeWidth,
            ),
            context,
          ),
        );
      }
    }
  }

  Future<void> _hydrateNeteaseCovers() async {
    final settings = ref.read(settingsPreferencesControllerProvider);
    if (settings.musicSource == MusicSource.local) return;
    try {
      final service = ref.read(neteaseServiceProvider);
      final collections = await Future.wait([
        service.library(NeteaseCollectionKind.album),
        service.library(NeteaseCollectionKind.playlist),
        service.library(NeteaseCollectionKind.podcast),
      ]);
      await ref
          .read(coverFlowFavoritesControllerProvider.notifier)
          .hydrateNeteaseCovers(collections.expand((items) => items));
    } on Object {
      // The existing shelf remains usable while offline.
    }
  }

  @override
  String get routeName => Routes.coverFlow.name;

  @override
  double get viewPortFraction => .54;

  @override
  List<CoverFlowAlbum> get displayItems =>
      ref.read(currentCoverFlowAlbumsProvider);

  @override
  void onSelectPressed() => _chooseAlbum(selectedDisplayItem);

  void _chooseAlbum(int index) {
    final albumDetail = ref
        .read(currentCoverFlowAlbumsProvider)
        .elementAt(index);
    unawaited(
      context.pushNamed(Routes.coverFlowSelection.name, extra: albumDetail),
    );
  }

  void _handleCoverTap(int index) {
    final page = pageController.hasClients
        ? (pageController.page ?? currentPage)
        : currentPage;
    if (index == page.round()) {
      _chooseAlbum(index);
      return;
    }
    unawaited(
      pageController.animateToPage(
        index,
        duration: const Duration(milliseconds: 300),
        curve: Curves.ease,
      ),
    );
  }

  @override
  Future<void> rotateForward() => _animateWheel(1);

  @override
  Future<void> rotateBackward() => _animateWheel(-1);

  Future<void> _animateWheel(int delta) async {
    final current = pageController.hasClients
        ? (pageController.page ?? _wheelTarget.toDouble()).round()
        : _wheelTarget;
    _wheelTarget = (_wheelTarget == current ? current : _wheelTarget) + delta;
    _wheelTarget = _wheelTarget.clamp(0, displayItems.length - 1);
    await pageController.animateToPage(
      _wheelTarget,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(currentCoverFlowAlbumsProvider);
    if (displayItems.isEmpty) {
      return CupertinoPageScaffold(
        child: Column(
          children: [
            StatusBar(title: Routes.coverFlow.title(context)),
            const Expanded(
              child: EmptyStateWidget(emptyDescription: '长按专辑可加入 Cover Flow'),
            ),
          ],
        ),
      );
    }

    final coverRatio = ref
        .read(settingsPreferencesControllerProvider)
        .coverRatio;
    return CupertinoPageScaffold(
      child: Column(
        children: [
          StatusBar(title: Routes.coverFlow.title(context)),
          const SizedBox(height: 10),
          Expanded(
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                SizedBox(
                  height: 230,
                  // The page itself no longer rebuilds on every scroll frame:
                  // each cover listens to the controller and only its transform
                  // is reapplied, so a swipe repaints instead of rebuilding.
                  child: PageView.builder(
                    controller: pageController,
                    itemCount: displayItems.length,
                    onPageChanged: (index) {
                      _wheelTarget = index;
                      unawaited(_precacheNeighborCovers(index));
                    },
                    itemBuilder: (context, index) => _CoverFlowCover(
                      index: index,
                      controller: pageController,
                      album: displayItems[index],
                      imageWidth: 230 * coverRatio,
                      onTap: () => _handleCoverTap(index),
                    ),
                  ),
                ),
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Column(
                      children: [
                        Text(
                          displayItems[selectedDisplayItem].title,
                          maxLines: 1,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          displayItems[selectedDisplayItem].firstArtist,
                          maxLines: 1,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
      ),
    );
  }
}

class _CoverFlowCover extends StatelessWidget {
  const _CoverFlowCover({
    required this.index,
    required this.controller,
    required this.album,
    required this.imageWidth,
    required this.onTap,
  });

  final int index;
  final PageController controller;
  final CoverFlowAlbum album;
  final double imageWidth;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, child) {
        final page = controller.hasClients
            ? (controller.page ?? controller.initialPage.toDouble())
            : controller.initialPage.toDouble();
        final relativePosition = index - page;
        final scale = (1 - relativePosition.abs()).clamp(0.2, 0.6) + 0.4;
        return Transform(
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.003)
            ..scaleByDouble(scale, scale, scale, 1)
            ..rotateY(relativePosition * 0.9),
          alignment: relativePosition >= 0
              ? Alignment.centerLeft
              : Alignment.centerRight,
          child: child,
        );
      },
      child: GestureDetector(
        onTap: onTap,
        child: AlbumReflectiveArt(
          imageWidth: imageWidth,
          thumbnailPath: album.coverUri,
          isOnDevice: album.source == CoverFlowAlbumSource.local,
          heroTag: album.heroTag,
        ),
      ),
    );
  }
}
