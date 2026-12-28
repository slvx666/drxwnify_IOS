#!/bin/bash
# Проверки формата на macOS без симулятора. Запуск: scripts/test.ps1 с Windows.
# Собирает чистые (без UIKit/GRDB) исходники приложения вместе с DrxwnifyTests/Host.
set -e
cd "$(dirname "$0")/.."
T="$(mktemp -d "${TMPDIR:-/tmp}/drx-host.XXXXXXXX")"
trap 'rm -rf "$T"' EXIT
PYTHON="/Applications/Xcode.app/Contents/Developer/usr/bin/python3"
[ -x "$PYTHON" ] || PYTHON="python3"

SOURCES=(
  Drxwnify/UI/Common/ThemePalette.swift
  Drxwnify/Friends/ChatReactionRules.swift
  Drxwnify/Storage/Prefs/PrefKey.swift
  Drxwnify/Storage/Prefs/PreferenceKeys.generated.swift
  Drxwnify/Storage/Prefs/TypedStore.swift
  Drxwnify/Storage/Prefs/PreferencesProto.swift
  Drxwnify/Storage/Prefs/AndroidPrefsXML.swift
  Drxwnify/Storage/Zip/ZipArchive.swift
  Drxwnify/Storage/Backup/BackupContents.swift
  Drxwnify/Support/HTTP.swift
  Drxwnify/Support/ProxyConfig.swift
  Drxwnify/Support/JSON.swift
  Drxwnify/Support/Localization.swift
  Drxwnify/Support/Lock.swift
  Drxwnify/Downloads/ID3TagWriter.swift
  Drxwnify/Downloads/TransportAudio.swift
  Drxwnify/Home/ConcertAlertRules.swift
  Drxwnify/Home/HomeFeedRules.swift
  Drxwnify/Library/CsvImport.swift
  Drxwnify/Playback/SponsorBlockManager.swift
  Drxwnify/Playback/PlaybackRecoveryRules.swift
  Drxwnify/Lyrics/LyricsProviders.swift
  Drxwnify/Lyrics/LyricsMatch.swift
  Drxwnify/Spotify/SpotifyModels.swift
  Drxwnify/Spotify/AlbumCache.swift
  Drxwnify/Spotify/SpotifyTrackSorting.swift
  Drxwnify/Spotify/SpotifyAuth.swift
  Drxwnify/Catalog/SongKey.swift
  Drxwnify/Catalog/LikedView.swift
  Drxwnify/Catalog/LocalLikeRules.swift
  Drxwnify/Catalog/YtmCatalog.swift
  Drxwnify/Catalog/YtmPodcast.swift
  Drxwnify/Resolver/AudioModels.swift
  Drxwnify/Resolver/FuzzyTrackMatch.swift
  Drxwnify/Resolver/ParallelAudioResolver.swift
  Drxwnify/Support/AppLinks.swift
  Drxwnify/Yandex/YandexIds.swift
  Drxwnify/Friends/Secp256k1.swift
  Drxwnify/Friends/Nostr.swift
  Drxwnify/Friends/CollabPlaylist.swift
  Drxwnify/Storage/Keychain.swift
  Drxwnify/Resolver/Providers/YouTubeAuth.swift
  Drxwnify/Resolver/Providers/YouTubeJsSolver.swift
  Drxwnify/Resolver/Providers/YouTubePoToken.swift
  Drxwnify/Resolver/Providers/YouTubeProvider.swift
  Drxwnify/Resolver/Providers/QobuzProvider.swift
  Drxwnify/Resolver/Providers/BandcampProvider.swift
  Drxwnify/Resolver/Providers/AudiusProvider.swift
  Drxwnify/Resolver/Soulseek/SlskProtocol.swift
)

"$PYTHON" scripts/nostr_vectors.py "$T/nostr.json"
"$PYTHON" scripts/test_fixtures.py make Drxwnify/Resources/Schema/song_v40.sql "$T/android.backup"
if ! swiftc -swift-version 5 -whole-module-optimization -Onone -D DRX_HOST_TESTS -o "$T/host-tests" "${SOURCES[@]}" DrxwnifyTests/Host/*.swift >"$T/compile.log" 2>&1; then
  cat "$T/compile.log"
  exit 1
fi
NOSTR_VECTORS="$T/nostr.json" LIVE="${LIVE:-0}" "$T/host-tests" "$T/android.backup" "$T/ios.backup"
"$PYTHON" scripts/test_fixtures.py verify "$T/ios.backup"
