import 'dart:io';

import 'package:classipod/features/netease/services/netease_playback_resolver.dart';
import 'package:classipod/features/settings/models/netease_audio_format.dart';
import 'package:classipod/features/settings/models/netease_flac_quality.dart';
import 'package:classipod/features/settings/models/netease_mp3_bitrate.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('MP3 uses the bitrate level on the plain endpoint', () {
    expect(
      NeteasePlaybackQuality.preferred(
        format: NeteaseAudioFormat.mp3,
        mp3Bitrate: NeteaseMp3Bitrate.kbps320,
        flacQuality: NeteaseFlacQuality.lossless,
      ),
      (level: 'exhigh', encodeType: 'mp3'),
    );
    expect(
      NeteasePlaybackQuality.mp3Level(NeteaseMp3Bitrate.kbps128),
      'standard',
    );
    expect(
      NeteasePlaybackQuality.mp3Level(NeteaseMp3Bitrate.kbps192),
      'higher',
    );
  });

  test('FLAC keeps the chosen quality and falls back to 320 kbps MP3', () {
    expect(
      NeteasePlaybackQuality.preferred(
        format: NeteaseAudioFormat.flac,
        mp3Bitrate: NeteaseMp3Bitrate.kbps320,
        flacQuality: NeteaseFlacQuality.jymaster,
      ),
      (level: 'jymaster', encodeType: 'flac'),
    );
    expect(
      NeteasePlaybackQuality.fallback(mp3Bitrate: NeteaseMp3Bitrate.kbps320),
      (level: 'exhigh', encodeType: 'mp3'),
    );
  });

  test('the service reads the plain player-url endpoint', () {
    final service = File(
      'lib/features/netease/services/netease_service.dart',
    ).readAsStringSync();

    expect(service, contains('api/song/enhance/player/url/v1'));
    expect(service, contains('NeteasePlaybackQuality.preferred('));
    expect(service, contains('NeteasePlaybackQuality.fallback('));
  });

  test(
    'the service uses the album and playlist endpoints that still list songs',
    () {
      final service = File(
        'lib/features/netease/services/netease_service.dart',
      ).readAsStringSync();

      expect(service, contains('api/v1/album/\$id'));
      expect(service, contains('api/v6/playlist/detail'));
      expect(service, contains('api/v3/song/detail'));
      expect(service, contains('api/album/sublist'));
    },
  );
}
