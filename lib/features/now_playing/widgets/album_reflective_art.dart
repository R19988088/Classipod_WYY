import 'dart:async';
import 'dart:math';

import 'package:classipod/core/constants/app_palette.dart';
import 'package:classipod/core/constants/assets.dart';
import 'package:classipod/core/constants/constants.dart';
import 'package:classipod/core/services/media_cache.dart';
import 'package:flutter/cupertino.dart';

class AlbumReflectiveArt extends StatefulWidget {
  final String? thumbnailPath;
  final bool isOnDevice;
  final double? imageWidth;
  final String heroTag;
  final bool tiltedImage;
  final bool flipOnEnter;
  final String? assetPath;

  const AlbumReflectiveArt({
    super.key,
    this.thumbnailPath,
    this.isOnDevice = true,
    this.imageWidth,
    required this.heroTag,
    this.tiltedImage = false,
    this.flipOnEnter = false,
    this.assetPath,
  });

  @override
  State<AlbumReflectiveArt> createState() => _AlbumReflectiveArtState();
}

class _AlbumReflectiveArtState extends State<AlbumReflectiveArt>
    with SingleTickerProviderStateMixin {
  static const double _cornerRadius = Constants.coverCornerRadius;
  static const double _reflectionRatio = 1 / 3;

  late final AnimationController _controller;
  late final Animation<double> _animation;

  @override
  void initState() {
    super.initState();
    // Only the entry flip needs a running controller. Every other screen
    // paints the reflection immediately: an idle 300 ms fade made the mirror
    // trail behind the cover each time a new page was built in Cover Flow.
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
      value: widget.flipOnEnter ? 0 : 1,
    );
    if (widget.flipOnEnter) unawaited(_controller.forward());
    _animation = CurvedAnimation(parent: _controller, curve: Curves.easeIn);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  ImageProvider<Object> _imageProvider(int decodeWidth) {
    if (widget.assetPath case final assetPath?) {
      return AssetImage(assetPath);
    }
    return coverArtProvider(
      path: widget.thumbnailPath,
      isOnDevice: widget.isOnDevice,
      decodeWidth: decodeWidth,
    );
  }

  @override
  Widget build(BuildContext context) {
    late final Matrix4 transform;
    if (widget.tiltedImage) {
      transform = Matrix4.identity()
        ..setEntry(3, 2, 0.003)
        ..rotateY(-0.12);
    } else {
      transform = Matrix4.identity();
    }

    final isDarkTheme =
        CupertinoTheme.of(context).brightness == Brightness.dark;
    final overlayTopColor = isDarkTheme
        ? AppPalette.darkReflectionOverlayColor1
        : const Color(0x66FFFFFF);
    final overlayBottomColor = isDarkTheme
        ? AppPalette.darkReflectionOverlayColor2
        : const Color(0xFFFFFFFF);
    final devicePixelRatio = MediaQuery.devicePixelRatioOf(context);

    return Hero(
      tag: widget.heroTag,
      flightShuttleBuilder:
          (
            flightContext,
            animation,
            flightDirection,
            fromHeroContext,
            toHeroContext,
          ) {
            late final Widget sourceWidget;
            late final Widget destinationWidget;
            switch (flightDirection) {
              case HeroFlightDirection.push:
                sourceWidget = fromHeroContext.widget;
                destinationWidget = toHeroContext.widget;
              case HeroFlightDirection.pop:
                sourceWidget = toHeroContext.widget;
                destinationWidget = fromHeroContext.widget;
            }
            return AnimatedBuilder(
              animation: animation,
              builder: (context, child) {
                if (animation.value < 0.01 || animation.value > 0.999) {
                  unawaited(_controller.forward());
                } else if (animation.isAnimating) {
                  _controller.reset();
                }
                return Transform(
                  transform: Matrix4.identity()..rotateY(animation.value * pi),
                  alignment: Alignment.center,
                  child: (animation.value > 0.5)
                      ? Transform.flip(flipX: true, child: destinationWidget)
                      : child,
                );
              },
              child: sourceWidget,
            );
          },
      child: AnimatedBuilder(
        animation: _animation,
        builder: (context, child) => Transform(
          transform: widget.flipOnEnter
              ? (Matrix4.identity()..rotateY((1 - _animation.value) * pi))
              : transform,
          alignment: Alignment.center,
          child: child,
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final availableWidth = constraints.hasBoundedWidth
                ? constraints.maxWidth
                : widget.imageWidth ?? 200;
            final availableHeight = constraints.hasBoundedHeight
                ? constraints.maxHeight
                : double.infinity;
            final requestedWidth = widget.imageWidth ?? availableWidth;
            final coverSize = min(
              min(requestedWidth, availableWidth),
              availableHeight / (1 + _reflectionRatio),
            );
            final reflectionHeight = coverSize * _reflectionRatio;
            // Covers arrive at 1000 px or more; decoding one at the box it is
            // painted in keeps a page of covers cheap and lets the reflection
            // share the cover's decoded image instead of decoding it again.
            final decodeWidth = coverDecodeWidth(coverSize, devicePixelRatio);

            Widget coverImage({required double height}) => Image(
              image: _imageProvider(decodeWidth),
              errorBuilder: (_, _, _) => Image.asset(
                Assets.defaultAlbumCoverImage,
                height: height,
                width: coverSize,
                fit: BoxFit.cover,
                cacheWidth: decodeWidth,
                cacheHeight: decodeWidth,
              ),
              height: height,
              width: coverSize,
              alignment: Alignment.bottomCenter,
              fit: BoxFit.cover,
            );

            final reflection = SizedBox(
              height: reflectionHeight,
              width: coverSize,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(_cornerRadius),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Transform.flip(
                      flipY: true,
                      child: coverImage(height: reflectionHeight),
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [overlayTopColor, overlayBottomColor],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );

            return RepaintBoundary(
              child: SizedBox(
                height: coverSize + reflectionHeight,
                width: coverSize,
                child: Column(
                  children: [
                    SizedBox.square(
                      dimension: coverSize,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(_cornerRadius),
                          boxShadow: [
                            BoxShadow(
                              color: CupertinoColors.black.withValues(
                                alpha: .28,
                              ),
                              blurRadius: 18,
                              offset: const Offset(0, 10),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(_cornerRadius),
                          child: coverImage(height: coverSize),
                        ),
                      ),
                    ),
                    if (widget.flipOnEnter)
                      FadeTransition(opacity: _animation, child: reflection)
                    else
                      reflection,
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
