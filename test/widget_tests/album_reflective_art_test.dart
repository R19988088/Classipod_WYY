import 'package:classipod/core/constants/constants.dart';
import 'package:classipod/features/now_playing/widgets/album_reflective_art.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('cover and reflection use one proportional geometry', (
    tester,
  ) async {
    await tester.pumpWidget(
      const CupertinoApp(
        home: Center(
          child: SizedBox(
            width: 150,
            height: 200,
            child: AlbumReflectiveArt(
              imageWidth: 200,
              heroTag: 'geometry-test',
            ),
          ),
        ),
      ),
    );

    final images = tester.widgetList<Image>(find.byType(Image)).toList();
    expect(images, hasLength(2));
    expect(images.first.width, images.last.width);
    expect(images.first.fit, BoxFit.cover);
    expect(images.last.fit, BoxFit.cover);
    expect(images.last.height, images.first.height! / 3);
  });

  testWidgets('the reflection is clipped with the cover corner radius', (
    tester,
  ) async {
    await tester.pumpWidget(
      const CupertinoApp(
        home: Center(
          child: SizedBox(
            width: 150,
            height: 200,
            child: AlbumReflectiveArt(imageWidth: 200, heroTag: 'corner-test'),
          ),
        ),
      ),
    );

    final clips = tester
        .widgetList<ClipRRect>(
          find.descendant(
            of: find.byType(AlbumReflectiveArt),
            matching: find.byType(ClipRRect),
          ),
        )
        .toList();
    expect(clips, hasLength(2));
    for (final clip in clips) {
      expect(
        clip.borderRadius,
        BorderRadius.circular(Constants.coverCornerRadius),
      );
    }
  });
}
