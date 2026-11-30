# Перенос Android 2.4.0 и последующих коммитов

Источник: `git -C ../android log --oneline v2.3.0..HEAD`. Автоматические `chore(spotify)` исключены; Lane отсутствует и не переносится. Статусы описывают код iOS, не подтверждение на устройстве.

| Коммиты Android | Файлы/область Android | Файлы/область iOS | Статус |
|---|---|---|---|
| `cd39296`, `c179033`, `c220f6d`, `5767aaf` | `YtmCatalog`, основной аккаунт, лайки, вход | `Catalog/YtmCatalog.swift`, `Catalog/MainAccount.swift`, `Library/LikeManager.swift`, `YouTubeLoginScreen` | основной аккаунт, поиск, лайки, медиатека и сохранение альбомов/подписок перенесены; полные browse/explore остаются открытыми |
| `e7cf2bf`, `82934af`, `6514683`, `019428a`, `afbffa8`, `d58252d`, `24e5d66` | `SongKey`, `LikedView`, `LocalLikes`, `SpotifyLikeCache`, `SyncUtils` | `Library/LikeManager.swift`, `Catalog/MainAccount.swift`, синхронизация Spotify | перенесено; host-тесты зелёные |
| `e8693d4`, `9b089a8`, `14a4ff4` | журнал пауз, конец файла, очередь без источника | `Playback/`, `Support/AudioJournal.swift` | перенесено |
| `58f4875`, `b1e76a4`, `08b181c`, `a485ebe`, `e93cf20`, `b44949b`, `a43286e`, `cd5a566`, `4d288e4` | рекомендации, кубик, радио, вступление | `Home/`, `UI/Player/MiniPlayerView.swift` | основные рекомендации есть; остаток поведения — этап D |
| `84f754f`, `da54493`, `f806480`, `aadccab`, `86c1882`, `fe6c953`, `cd964ca`, `eb35238`, `8474c02`, `b0f4744`, `640a266`, `d813bb6` | стабильность воспроизведения, очереди, экспорт, загрузки | `Playback/`, `Downloads/`, `UI/Player/` | очередь, радио, сеть, экспорт, версии и загрузки перенесены; длительная игра YouTube ждёт проверки на устройстве |
| `18ef9fc`, `9264724` | дискография и выделение | `UI/Spotify/ArtistDiscographyScreen.swift`, `SpotifyAPI.artistReleases` | полный REST+overview перенесён; ждёт host/сборки |
| `3e4ec0c` | выбор исполнителя | `UI/Player/PlayerScreen.swift` | код перенесён, ждёт сборки |
| `3c66555`, `f80e1ca`, `3fb8570` | общие плейлисты | `Friends/CollabPlaylist*`, `UI/Friends/CollabPlaylistScreen.swift` | Nostr/JSON/очередь/ссылки/UI перенесены; ждут host/сборки, живой Android не проверялся |
| `27a1aa1`, `ad2ff56` | устойчивость чатов и push | `Friends/`, `App/BackgroundRefresh.swift` | чаты и collab-заявки проверяются в фоне; локальные уведомления, без APNs; ждёт сборки |
| `ec0c666` | полная синхронизация лайков | `Library/LikeManager.swift`, `Spotify/` | перенесено |
| `ca62b0c`, `3f0fa78` | CloudTips, журналы, итоги VK | `UI/Settings/`, `Support/AppLogs.swift`, `Catalog/ServiceStats.swift` | код перенесён, ждёт сборки |
| `d679b1a`, `e6e2588`, `be2a0d8`, `471d65e`, `d98f6e5`, `71828cb`, `f675d91`, `9264724`, `d948bbf`, `4780daa`, `cfc81fb`, `4f939b9`, `b6c547b`, `8830ade`, `757d8b0`, `81835b5`, `aea88fd`, `a9c8530`, `38ec524`, `fdc631d`, `b0f975b`, `46b0fbe` | темы и оформление плеера | `UI/Theme/`, `UI/Player/` | этап E; незакоммиченную доводку не переносить |
| `f041d3c`, `16857cc` | значок Graffiti | ресурс `graffiti.png` | перенесён, ждёт сборки |
| `e27e218` | обзоры двух треков и итоги | `Home/Reviews*`, `UI/Story/` | сверить в этапе C |
| `fbfb833`, `42c5586`, `7c2059f`, `5fa8e91`, `90e28bf`, `01cd28e`, `210296e`, `266bfe4`, `95d9e66` | документация, сайт, отменённые эксперименты | — | перенос приложения не требуется |
| `0311408`, `d813bb6` | музыкальная панель чата | `UI/Friends/ChatMusicPicker.swift` | сверить в этапе C |
