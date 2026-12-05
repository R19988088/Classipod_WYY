import 'package:classipod/features/settings/models/netease_audio_format.dart';
import 'package:classipod/features/settings/models/netease_flac_quality.dart';
import 'package:classipod/features/settings/models/netease_mp3_bitrate.dart';

/// One `level`/`encodeType` pair the plain player-url endpoint understands.
typedef NeteaseAudioQuality = ({String level, String encodeType});

/// Maps the quality picked in settings onto the plain
/// `/api/song/enhance/player/url/v1` endpoint, and keeps one fallback rung so a
/// song that is not licensed at the requested quality still plays at MP3.
///
/// The reference client never asks the encrypted EAPI for playback addresses:
/// it reads the plain endpoint, which the server answers for every account
/// that can log in, and quietly downgrades the level when the account may not
/// have it.
abstract final class NeteasePlaybackQuality {
  static NeteaseAudioQuality preferred({
    required NeteaseAudioFormat format,
    required NeteaseMp3Bitrate mp3Bitrate,
    required NeteaseFlacQuality flacQuality,
  }) => switch (format) {
    NeteaseAudioFormat.mp3 => (level: mp3Level(mp3Bitrate), encodeType: 'mp3'),
    NeteaseAudioFormat.flac => (level: flacQuality.name, encodeType: 'flac'),
  };

  /// The rung every song falls back to when the preferred quality is not
  /// available for this account or for this track.
  static NeteaseAudioQuality fallback({
    required NeteaseMp3Bitrate mp3Bitrate,
  }) => (level: mp3Level(mp3Bitrate), encodeType: 'mp3');

  static String mp3Level(NeteaseMp3Bitrate bitrate) => switch (bitrate) {
    NeteaseMp3Bitrate.kbps128 => 'standard',
    NeteaseMp3Bitrate.kbps192 => 'higher',
    NeteaseMp3Bitrate.kbps320 => 'exhigh',
  };
}
