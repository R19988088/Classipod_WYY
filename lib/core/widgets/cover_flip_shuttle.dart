import 'dart:math';

import 'package:flutter/widgets.dart';

/// Flips artwork 180° around its Y axis while a Hero flight is in progress.
///
/// Used by the album list and the collection pages so that entering a
/// collection plays the same cover flip as the Cover Flow carousel.
Widget coverFlipShuttleBuilder(
  BuildContext flightContext,
  Animation<double> animation,
  HeroFlightDirection flightDirection,
  BuildContext fromHeroContext,
  BuildContext toHeroContext,
) {
  final fromHero = fromHeroContext.widget;
  final toHero = toHeroContext.widget;
  final source = flightDirection == HeroFlightDirection.push
      ? fromHero
      : toHero;
  final destination = flightDirection == HeroFlightDirection.push
      ? toHero
      : fromHero;
  return AnimatedBuilder(
    animation: animation,
    child: source,
    builder: (context, child) => Transform(
      transform: Matrix4.identity()..rotateY(animation.value * pi),
      alignment: Alignment.center,
      child: animation.value > 0.5
          ? Transform.flip(flipX: true, child: destination)
          : child,
    ),
  );
}
