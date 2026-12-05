import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:classipod/core/models/music_metadata.dart';
import 'package:classipod/features/netease/models/netease_models.dart';
import 'package:classipod/features/netease/services/netease_crypto.dart';
import 'package:classipod/features/netease/services/netease_parser.dart';
import 'package:classipod/features/netease/services/netease_playback_resolver.dart';
import 'package:classipod/features/settings/models/netease_audio_format.dart';
import 'package:classipod/features/settings/models/netease_flac_quality.dart';
import 'package:classipod/features/settings/models/netease_mp3_bitrate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

final neteaseServiceProvider = Provider<NeteaseService>(
  (_) => NeteaseService(),
);

final neteaseSessionProvider =
    AsyncNotifierProvider<NeteaseSessionNotifier, NeteaseProfile?>(
      NeteaseSessionNotifier.new,
    );

final neteaseArtistsProvider = FutureProvider<List<NeteaseArtist>>(
  (ref) => ref.watch(neteaseServiceProvider).artists(),
);

class NeteaseSessionNotifier extends AsyncNotifier<NeteaseProfile?> {
  @override
  Future<NeteaseProfile?> build() =>
      ref.read(neteaseServiceProvider).restoreProfile();

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(
      () => ref.read(neteaseServiceProvider).restoreProfile(),
    );
  }
}

class NeteaseService {
  static const _cookiesKey = 'netease.cookies';
  static const _profileKey = 'netease.profile';
  static const _userAgent =
      'Mozilla/5.0 (Linux; Android 10; Classipod) '
      'AppleWebKit/537.36 Chrome/124.0.0.0 Mobile Safari/537.36';

  final HttpClient _http = HttpClient()
    ..userAgent = _userAgent
    ..connectionTimeout = const Duration(seconds: 12)
    ..idleTimeout = const Duration(seconds: 20);
  final Map<String, String> _cookies = {};
  final Map<NeteaseCollectionKind, Future<List<NeteaseCollection>>>
  _libraryCache = {};
  final Map<String, Future<List<NeteaseTrack>>> _tracksCache = {};
  Future<List<NeteaseArtist>>? _artistsCache;
  final Map<String, Future<List<NeteaseTrack>>> _artistSongsCache = {};
  bool _restored = false;
  NeteaseProfile? _profile;

  NeteaseProfile? get profile => _profile;

  Future<NeteaseProfile?> restoreProfile() async {
    await _restore();
    // Older backups stored the session cookie without the profile snapshot.
    // Rehydrate the profile from the existing session so those backups remain
    // usable without forcing another QR login.
    if (_profile == null && _cookies.containsKey('MUSIC_U')) {
      try {
        final account = await _postWeapi(
          'https://music.163.com/weapi/w/nuser/account/get',
          const {},
        ).timeout(const Duration(seconds: 8));
        _profile = NeteaseParser.profile(account);
        await _persist();
      } on Object {
        // Keep the restored cookie; the next authenticated request can retry.
      }
    }
    return _profile;
  }

  Future<NeteaseQrChallenge> createQrLogin() async {
    await _restore();
    await _get(Uri.parse('https://music.163.com/'));
    final root = await _postWeapi(
      'https://music.163.com/weapi/login/qrcode/unikey',
      {'type': 3},
    );
    return NeteaseQrChallenge(NeteaseParser.qrKey(root));
  }

  Future<NeteaseQrStatus> checkQrLogin(String key) async {
    final root = await _postWeapi(
      'https://music.163.com/weapi/login/qrcode/client/login',
      {'key': key, 'type': 3},
    );
    final status = NeteaseParser.qrStatus(root);
    if (status == NeteaseQrStatus.confirmed) {
      _clearCaches();
      final account = await _postWeapi(
        'https://music.163.com/weapi/w/nuser/account/get',
        const {},
      );
      _profile = NeteaseParser.profile(account);
      await _persist();
    }
    return status;
  }

  Future<void> logout() async {
    _clearCaches();
    _cookies.clear();
    _profile = null;
    final preferences = SharedPreferencesAsync();
    await Future.wait([
      preferences.remove(_cookiesKey),
      preferences.remove(_profileKey),
    ]);
  }

  Future<List<NeteaseCollection>> library(NeteaseCollectionKind kind) async {
    final cached = _libraryCache[kind];
    if (cached != null) return cached;
    final request = _loadLibrary(kind);
    _libraryCache[kind] = request;
    try {
      return await request;
    } catch (_) {
      final _ = _libraryCache.remove(kind);
      rethrow;
    }
  }

  Future<List<NeteaseCollection>> refreshLibrary(NeteaseCollectionKind kind) {
    final _ = _libraryCache.remove(kind);
    return library(kind);
  }

  Future<NeteaseCollection> privateRadar() async {
    await _requireProfile();
    return NeteaseParser.privateRadar(
      await _postWeapi(
        'https://music.163.com/weapi/v1/discovery/recommend/resource',
        const {},
      ),
    );
  }

  Future<List<NeteaseTrack>> dailyRecommendedTracks() async {
    await _requireProfile();
    return NeteaseParser.dailyRecommendedTracks(
      await _postWeapi(
        'https://music.163.com/weapi/v3/discovery/recommend/songs',
        const {'afresh': 'true'},
      ),
    );
  }

  Future<List<NeteaseArtist>> artists() async {
    final cached = _artistsCache;
    if (cached != null) return cached;
    final request = _loadArtists();
    _artistsCache = request;
    try {
      return await request;
    } catch (_) {
      _artistsCache = null;
      rethrow;
    }
  }

  Future<List<NeteaseArtist>> refreshArtists() {
    _artistsCache = null;
    return artists();
  }

  Future<List<NeteaseArtist>> _loadArtists() async {
    await _requireProfile();
    return NeteaseParser.artists(
      await _postWeapi('https://music.163.com/weapi/artist/sublist', {
        'offset': '0',
        'limit': '1000',
        'total': 'true',
      }),
    );
  }

  Future<List<NeteaseTrack>> artistSongs(String artistId) async {
    final cached = _artistSongsCache[artistId];
    if (cached != null) return cached;
    final request = _loadArtistSongs(artistId);
    _artistSongsCache[artistId] = request;
    try {
      return await request;
    } catch (_) {
      final _ = _artistSongsCache.remove(artistId);
      rethrow;
    }
  }

  Future<List<NeteaseTrack>> _loadArtistSongs(String artistId) async {
    await _requireProfile();
    const limit = 100;
    var offset = 0;
    var more = true;
    final songs = <NeteaseTrack>[];
    final ids = <String>{};
    while (more) {
      final root =
          await _postPlain('https://music.163.com/api/v1/artist/songs', {
            'id': artistId,
            'private_cloud': 'true',
            'work_type': '1',
            'order': 'hot',
            'offset': '$offset',
            'limit': '$limit',
          });
      final page = NeteaseParser.artistSongs(root);
      final previousCount = songs.length;
      for (final song in page) {
        if (ids.add(song.id)) songs.add(song);
      }
      more =
          root['more'] == true &&
          page.isNotEmpty &&
          songs.length > previousCount;
      offset += page.length;
    }
    return songs;
  }

  Future<List<NeteaseCollection>> _loadLibrary(
    NeteaseCollectionKind kind,
  ) async {
    final profile = await _requireProfile();
    return switch (kind) {
      NeteaseCollectionKind.album => _albumSubscriptions(),
      NeteaseCollectionKind.playlist => _playlistSubscriptions(profile),
      NeteaseCollectionKind.podcast => _podcastSubscriptions(),
    };
  }

  /// The plain `/api/album/sublist` pages carry the subscriptions the weapi
  /// envelope now answers with an empty `sub` for, so read the plain endpoint
  /// first and only fall back to the envelope when it refuses.
  Future<List<NeteaseCollection>> _albumSubscriptions() async {
    final rows = <NeteaseCollection>[];
    try {
      for (var offset = 0; offset < 500; offset += 100) {
        final root = await _getJson(
          Uri.parse(
            'https://music.163.com/api/album/sublist'
            '?csrf_token=${_cookies['__csrf'] ?? ''}'
            '&limit=100&offset=$offset&total=true',
          ),
        );
        final page = (root['data'] as List?) ?? (root['sub'] as List?);
        if (page == null || page.isEmpty) break;
        rows.addAll(NeteaseParser.albums({'code': 200, 'data': page}));
        if (page.length < 100) break;
      }
    } on Object {
      // Fall back to the encrypted envelope below.
    }
    if (rows.isNotEmpty) return rows;
    return NeteaseParser.albums(
      await _postWeapi('https://music.163.com/weapi/album/sublist', {
        'offset': '0',
        'limit': '1000',
        'total': 'true',
      }),
    );
  }

  /// `/api/user/playlist` caps a page at 200 rows, so a library with more than
  /// 200 playlists needs every page or the tail silently disappears.
  Future<List<NeteaseCollection>> _playlistSubscriptions(
    NeteaseProfile profile,
  ) async {
    final rows = <Map>[];
    try {
      for (var offset = 0; offset < 4000; offset += 200) {
        final root = await _getJson(
          Uri.parse(
            'https://music.163.com/api/user/playlist/'
            '?uid=${profile.id}&limit=200&offset=$offset',
          ),
        );
        final page = (root['playlist'] as List? ?? const [])
            .whereType<Map>()
            .toList();
        if (page.isEmpty) break;
        rows.addAll(page);
        if (page.length < 200) break;
      }
    } on Object {
      // A failed later page must not blank the playlists already loaded.
    }
    if (rows.isNotEmpty) {
      return NeteaseParser.playlists({'code': 200, 'playlist': rows});
    }
    return NeteaseParser.playlists(
      await _postWeapi('https://music.163.com/weapi/user/playlist', {
        'uid': profile.id,
        'offset': '0',
        'limit': '1000',
        'includeVideo': 'true',
      }),
    );
  }

  Future<List<NeteaseCollection>> _podcastSubscriptions() async {
    try {
      final collections = NeteaseParser.podcasts(
        await _postWeapi('https://music.163.com/weapi/dj/sublist', {
          'limit': '1000',
          'offset': '0',
          'total': 'true',
        }),
      );
      if (collections.isNotEmpty) return collections;
    } on Object {
      // Fall back to the older endpoint below.
    }
    return NeteaseParser.podcasts(
      await _postWeapi('https://music.163.com/weapi/djradio/get/subed', {
        'offset': '0',
        'limit': '1000',
        'total': 'true',
      }),
    );
  }

  Future<List<NeteaseTrack>> tracks(NeteaseCollection collection) async {
    final key = '${collection.kind.name}:${collection.id}';
    final cached = _tracksCache[key];
    if (cached != null) return cached;
    final request = _loadTracks(collection);
    _tracksCache[key] = request;
    try {
      return await request;
    } catch (_) {
      final _ = _tracksCache.remove(key);
      rethrow;
    }
  }

  Future<List<NeteaseTrack>> _loadTracks(NeteaseCollection collection) async {
    await _requireProfile();
    return switch (collection.kind) {
      NeteaseCollectionKind.album => _albumTracks(collection.id),
      NeteaseCollectionKind.playlist => _playlistTracks(collection.id),
      NeteaseCollectionKind.podcast => NeteaseParser.podcastTracks(
        await _postWeapi('https://music.163.com/weapi/dj/program/byradio', {
          'radioId': collection.id,
          'offset': '0',
          'limit': '1000',
          'asc': 'false',
        }),
        collection,
      ),
    };
  }

  /// `/api/album/{id}` stopped returning songs and only answers the album
  /// metadata; `/api/v1/album/{id}` still carries the full `songs` array.
  Future<List<NeteaseTrack>> _albumTracks(String id) async {
    for (final endpoint in [
      'https://music.163.com/api/v1/album/$id',
      'https://music.163.com/api/album/$id',
    ]) {
      try {
        final tracks = NeteaseParser.albumTracks(
          await _getJson(Uri.parse(endpoint)),
        );
        if (tracks.isNotEmpty) return tracks;
      } on Object {
        // Try the next endpoint; the encrypted envelope is the last resort.
      }
    }
    return NeteaseParser.albumTracks(
      await _postWeapi('https://interface.music.163.com/weapi/v1/album/$id', {
        'n': '100000',
        's': '8',
      }),
    );
  }

  /// Resolves the playable stream for every track of a collection. Songs the
  /// account may not play at the requested quality fall back to MP3 instead of
  /// disappearing from the queue, which is what the reference client does.
  Future<List<MusicMetadata>> playableTracks(
    List<NeteaseTrack> tracks, {
    String? preferredTrackId,
    NeteaseAudioFormat format = NeteaseAudioFormat.mp3,
    NeteaseMp3Bitrate mp3Bitrate = NeteaseMp3Bitrate.kbps320,
    NeteaseFlacQuality flacQuality = NeteaseFlacQuality.lossless,
  }) async {
    if (tracks.isEmpty) return const [];
    await _requireProfile();
    final urls = await _resolvePlaybackUrls(
      tracks.map((track) => track.id).toList(),
      format: format,
      mp3Bitrate: mp3Bitrate,
      flacQuality: flacQuality,
    );
    if (preferredTrackId != null && !urls.containsKey(preferredTrackId)) {
      throw StateError('该曲目暂无播放权限，可能需要会员或已下架');
    }
    return [
      for (var index = 0; index < tracks.length; index++)
        if (urls[tracks[index].id] case final String url)
          MusicMetadata(
            trackName: tracks[index].title,
            trackArtistNames: [tracks[index].artist],
            albumName: tracks[index].album,
            albumArtistName: tracks[index].artist,
            trackNumber: index + 1,
            albumLength: tracks.length,
            trackDuration: tracks[index].durationMs,
            filePath: url,
            thumbnailPath: tracks[index].coverUrl,
            originalSongIndex: int.parse(tracks[index].id),
            isOnDevice: false,
          ),
    ];
  }

  Future<String> playbackUrl(
    String trackId, {
    NeteaseAudioFormat format = NeteaseAudioFormat.mp3,
    NeteaseMp3Bitrate mp3Bitrate = NeteaseMp3Bitrate.kbps320,
    NeteaseFlacQuality flacQuality = NeteaseFlacQuality.lossless,
  }) async {
    await _requireProfile();
    final urls = await _resolvePlaybackUrls(
      [trackId],
      format: format,
      mp3Bitrate: mp3Bitrate,
      flacQuality: flacQuality,
    );
    if (urls[trackId] case final String url) return url;
    // The encrypted envelope is only a last resort for accounts whose session
    // the plain endpoint refuses; it no longer carries most catalogue songs.
    try {
      return NeteaseParser.playbackUrl(
        await _postWeapi(
          'https://music.163.com/weapi/song/enhance/player/url',
          {'ids': '[$trackId]', 'br': '${mp3Bitrate.apiValue}'},
        ),
      );
    } on Object {
      throw StateError('该曲目暂无播放权限，可能需要会员或已下架');
    }
  }

  Future<Map<String, String>> _resolvePlaybackUrls(
    List<String> ids, {
    required NeteaseAudioFormat format,
    required NeteaseMp3Bitrate mp3Bitrate,
    required NeteaseFlacQuality flacQuality,
  }) async {
    final urls = <String, String>{};
    if (ids.isEmpty) return urls;
    final preferred = NeteasePlaybackQuality.preferred(
      format: format,
      mp3Bitrate: mp3Bitrate,
      flacQuality: flacQuality,
    );
    Object? failure = await _collectSongUrls(
      ids,
      quality: preferred,
      urls: urls,
    );
    final missing = [
      for (final id in ids)
        if (!urls.containsKey(id)) id,
    ];
    if (missing.isNotEmpty) {
      final fallback = NeteasePlaybackQuality.fallback(mp3Bitrate: mp3Bitrate);
      if (fallback != preferred) {
        failure = await _collectSongUrls(
          missing,
          quality: fallback,
          urls: urls,
          previousFailure: failure,
        );
      }
    }
    if (urls.isEmpty && failure != null) {
      Error.throwWithStackTrace(failure, StackTrace.current);
    }
    return urls;
  }

  /// Reads the plain player-url endpoint page by page, a few pages at a time.
  /// A page that fails must not blank the songs the other pages already
  /// resolved, so the failure is returned instead of thrown.
  Future<Object?> _collectSongUrls(
    List<String> ids, {
    required NeteaseAudioQuality quality,
    required Map<String, String> urls,
    Object? previousFailure,
  }) async {
    Object? failure = previousFailure;
    final pages = <List<String>>[
      for (var offset = 0; offset < ids.length; offset += 200)
        ids.sublist(offset, min(offset + 200, ids.length)),
    ];
    var nextPage = 0;
    Future<void> worker() async {
      while (true) {
        final index = nextPage++;
        if (index >= pages.length) return;
        try {
          _collectPlaybackUrls(
            await _songUrls(pages[index], quality: quality),
            urls,
          );
        } catch (error) {
          failure ??= error;
        }
      }
    }

    await Future.wait([
      for (var i = 0; i < min(4, pages.length); i++) worker(),
    ]);
    return failure;
  }

  Future<Map<String, dynamic>> _songUrls(
    List<String> ids, {
    required NeteaseAudioQuality quality,
  }) {
    final query = <String, String>{
      'ids': jsonEncode([for (final id in ids) int.tryParse(id) ?? id]),
      'level': quality.level,
      'encodeType': quality.encodeType,
      if (quality.level == NeteaseFlacQuality.sky.name) 'immerseType': 'c51',
    };
    return _getJson(
      Uri.parse(
        'https://music.163.com/api/song/enhance/player/url/v1',
      ).replace(queryParameters: query),
    );
  }

  void _collectPlaybackUrls(
    Map<String, dynamic> root,
    Map<String, String> urls,
  ) {
    final code = root['code'];
    if (code is num && code != 200) {
      throw FormatException(
        '获取播放地址失败：${root['message'] ?? root['msg'] ?? code}',
      );
    }
    final data = root['data'];
    if (data is! List) throw const FormatException('播放响应缺少 data');
    for (final item in data.whereType<Map>()) {
      final id = item['id'];
      final url = item['url'];
      if (id == null || url is! String || url.isEmpty || url == 'null') {
        continue;
      }
      urls['$id'] = url.replaceFirst('http://', 'https://');
    }
  }

  Future<List<NeteaseTrack>> _playlistTracks(String id) async {
    final root = await _playlistDetail(id);
    final playlist = root['playlist'];
    if (playlist is! Map) throw const FormatException('歌单详情缺少 playlist');
    final cover = NeteaseParser.coverUrlFromCollection(playlist);
    final tracks = NeteaseParser.playlistTracks(root, fallbackCover: cover);
    final requestedIds = (playlist['trackIds'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => item['id'])
        .whereType<num>()
        .map((id) => id.toInt())
        .toList();
    final known = {for (final track in tracks) track.id};
    final missing = requestedIds
        .where((id) => !known.contains('$id'))
        .take(2000)
        .toList();
    final extras = <NeteaseTrack>[];
    for (var offset = 0; offset < missing.length; offset += 400) {
      final page = missing.sublist(offset, min(offset + 400, missing.length));
      try {
        extras.addAll(await _songDetails(page));
      } on Object {
        // A failed page must not drop the songs already loaded.
      }
    }
    final all = [...tracks, ...extras];
    if (requestedIds.isEmpty) return all;
    final byId = {for (final track in all) track.id: track};
    final ordered = <NeteaseTrack>[];
    final seen = <String>{};
    for (final id in requestedIds) {
      final track = byId['$id'];
      if (track != null && seen.add(track.id)) ordered.add(track);
    }
    for (final track in all) {
      if (seen.add(track.id)) ordered.add(track);
    }
    return ordered;
  }

  Future<Map<String, dynamic>> _playlistDetail(String id) async {
    try {
      return await _getJson(
        Uri.parse('https://music.163.com/api/v6/playlist/detail?id=$id&n=1000'),
      );
    } on Object {
      return _postWeapi('https://music.163.com/weapi/v6/playlist/detail', {
        'id': id,
        'n': '1000',
        's': '8',
      });
    }
  }

  Future<List<NeteaseTrack>> _songDetails(List<int> ids) async {
    final payload = jsonEncode([
      for (final id in ids) {'id': id},
    ]);
    try {
      final tracks = NeteaseParser.tracks(
        await _postPlain('https://music.163.com/api/v3/song/detail', {
          'c': payload,
        }),
      );
      if (tracks.isNotEmpty) return tracks;
    } on Object {
      // Fall back to the encrypted envelope below.
    }
    return NeteaseParser.tracks(
      await _postWeapi('https://music.163.com/weapi/v3/song/detail', {
        'c': payload,
        'ids': jsonEncode(ids),
      }),
    );
  }

  Future<NeteaseProfile> _requireProfile() async {
    await _restore();
    if (_profile == null || !_cookies.containsKey('MUSIC_U')) {
      throw StateError('请先在设置中登录网易云音乐');
    }
    return _profile!;
  }

  void _clearCaches() {
    _libraryCache.clear();
    _tracksCache.clear();
    _artistsCache = null;
    _artistSongsCache.clear();
  }

  Future<void> _restore() async {
    if (_restored) return;
    final preferences = SharedPreferencesAsync();
    final cookiesJson = await preferences.getString(_cookiesKey);
    final profileJson = await preferences.getString(_profileKey);
    if (cookiesJson != null) {
      try {
        final values = jsonDecode(cookiesJson);
        if (values is Map) {
          _cookies.addAll(
            values.map((key, value) => MapEntry('$key', '$value')),
          );
        }
      } on FormatException {
        // Accept the cookie-header representation used by older backups.
        for (final pair in cookiesJson.split(';')) {
          final separator = pair.indexOf('=');
          if (separator <= 0) continue;
          _cookies[pair.substring(0, separator).trim()] = pair
              .substring(separator + 1)
              .trim();
        }
      }
    }
    if (profileJson != null) {
      final value = jsonDecode(profileJson);
      if (value is Map<String, dynamic>) {
        _profile = NeteaseProfile.fromJson(value);
      } else if (value is Map) {
        _profile = NeteaseProfile.fromJson(Map<String, dynamic>.from(value));
      }
    }
    _restored = true;
  }

  Future<void> _persist() async {
    final preferences = SharedPreferencesAsync();
    await preferences.setString(_cookiesKey, jsonEncode(_cookies));
    if (_profile != null) {
      await preferences.setString(_profileKey, jsonEncode(_profile!.toJson()));
    }
  }

  Future<Map<String, dynamic>> _postWeapi(
    String url,
    Map<String, dynamic> payload,
  ) {
    final target = Uri.parse(
      url,
    ).replace(queryParameters: {'csrf_token': _cookies['__csrf'] ?? ''});
    return _post(target, NeteaseCrypto.weapi(payload));
  }

  Future<Map<String, dynamic>> _postPlain(
    String url,
    Map<String, String> payload,
  ) => _post(Uri.parse(url), payload);

  Future<Map<String, dynamic>> _post(Uri uri, Map<String, String> form) async {
    final request = await _http.postUrl(uri);
    request.followRedirects = false;
    _headers(request);
    request.headers.contentType = ContentType(
      'application',
      'x-www-form-urlencoded',
      charset: 'utf-8',
    );
    request.write(
      form.entries
          .map(
            (entry) =>
                '${Uri.encodeQueryComponent(entry.key)}='
                '${Uri.encodeQueryComponent(entry.value)}',
          )
          .join('&'),
    );
    return _response(await request.close());
  }

  Future<Map<String, dynamic>> _getJson(Uri uri) async {
    final request = await _http.getUrl(uri);
    request.followRedirects = false;
    _headers(request);
    return _response(await request.close());
  }

  Future<Map<String, dynamic>> _get(Uri uri) async {
    final request = await _http.getUrl(uri);
    request.followRedirects = false;
    _headers(request);
    return _response(await request.close(), requireJson: false);
  }

  void _headers(HttpClientRequest request, {Map<String, String>? cookies}) {
    request.headers
      ..set(HttpHeaders.acceptHeader, '*/*')
      ..set(HttpHeaders.acceptLanguageHeader, 'zh-CN,zh-Hans;q=0.9')
      ..set(HttpHeaders.refererHeader, 'https://music.163.com/');
    final requestCookies = cookies ?? _cookies;
    if (requestCookies.isNotEmpty) {
      request.headers.set(
        HttpHeaders.cookieHeader,
        requestCookies.entries
            .map((entry) => '${entry.key}=${entry.value}')
            .join('; '),
      );
    }
  }

  Future<Map<String, dynamic>> _response(
    HttpClientResponse response, {
    bool requireJson = true,
  }) async {
    final setCookies =
        response.headers[HttpHeaders.setCookieHeader] ?? const [];
    _cookies.addAll(NeteaseParser.cookies(setCookies));
    if (_cookies.isNotEmpty) {
      _cookies.putIfAbsent('os', () => 'pc');
      _cookies.putIfAbsent('appver', () => '8.10.35');
    }
    final body = await utf8.decoder.bind(response).join();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException('网易云请求失败（HTTP ${response.statusCode}）');
    }
    if (!requireJson) return const {};
    final value = jsonDecode(body);
    if (value is! Map) throw const FormatException('网易云响应不是 JSON 对象');
    return Map<String, dynamic>.from(value);
  }
}
