# План для ИИ-агентов: iOS-версия Drxwnify — полный паритет с Android и системный интерфейс

Составлен 28.11.2026 по просьбе владельца. **Это главный документ для каждого агента, который работает над `ios/`.**
Идти по этапам сверху вниз, отмечать галочки `[x]` в этом файле, после каждой вехи обновлять `PROGRESS.md`.
Где этот план расходится со старым `../IOS_BUILD_PROMPT.md`, прав этот план (раздел 2 «Что изменилось»).

Цель владельца: на iPhone **все функции, экраны, кнопки, окна и плашки настроек Android-версии**, но в **системном
виде iOS**: на iOS 15–25 — классический системный интерфейс, на iOS 26+ — Liquid Glass. Порядок пунктов и
формулировки могут отличаться от Android, функции — нет.

---

## 0. Как начать сессию (каждый агент, каждый раз)

1. Прочитать: этот файл целиком → `PROGRESS.md` (только начало и последнюю веху) → `DECISIONS.md` (последние разделы)
   → `KNOWN_ISSUES.md` → `DEVICES.md` (iPhone) → `SIMULATOR.md` (VM и iOS 26).
2. Найти первую незакрытую галочку в разделе 6 — с неё и продолжать.
3. `cd ios; git status; git log --oneline -5` — понять, что уже сделано. Чужие незакоммиченные файлы не трогать.
4. Проверить готовность железа (раздел 3.5): свободная память, не идёт ли игра, отвечает ли VM, подключён ли iPhone.
5. Писать владельцу **по-русски**, коротко. Вопросы задавать, только если без ответа нельзя продолжать
   (решения ниже уже приняты; спорное — выбрать самому и записать в `DECISIONS.md`).

---

## 1. Принятые решения (владелец, 28.11.2026) — не пересматривать

| # | Решение |
|---|---|
| Р1 | **Минимум iOS 15.0** (было 14). iOS 15 ставится на те же iPhone, что и iOS 14 (6s и новее). В `project.yml` → `deploymentTarget: iOS: "15.0"`. API новее 15 — только под `if #available` с фолбэком. |
| Р2 | **Интерфейс как у системных приложений Apple** (Музыка, Подкасты, Настройки) — решение за агентом по HIG; владелец в устройстве iOS не разбирается и доверяет. Подробно — раздел 4. Кратко: системная панель вкладок вместо своей капсулы, мини-плеер над ней, большие заголовки, системный поиск, системные меню, листы, свайпы, настройки списком `insetGrouped`. |
| Р3 | **Каждую готовую сборку пушить на GitHub и выкладывать релизом** с `.ipa` (`scripts/release.ps1`, репозиторий `slvx666/drxwnify_IOS`, ветка `ios`). Отменяет запись «не пушить» от 19.11.2026 в `DECISIONS.md`. |
| Р4 | **Чартов нет** ни на iPhone, ни на Android. Человеку без аккаунта сервиса или с малым числом прослушиваний/лайков/исполнителей главная показывает **рекомендации владельца** (сайт обзоров drxwnslvt / его Telegram-канал) — это «главная новичка», Android `home/StarterPicks.kt` (до 20 прослушиваний — только подборки сайта, с 20 — смешиваются со своими, с 75 — только свои), iOS `Home/StarterPicks.swift`. На Android маршрут `charts_screen` остался в `NavigationBuilder.kt`, но на него ничего не ведёт — на iOS его не переносить. |
| Р5 | **Меню «⋯» трека/альбома/плейлиста/артиста — системное** `Menu`/`contextMenu` с разделами и подменю (решение агента, раздел 4.2). |
| Р6 | **Lane не трогаем**: ни переносить, ни брать за образец. Это незакоммиченная работа другой сессии в `android/` (`LaneAccess.kt`, `LaneLyricsProvider.kt`, `LaneSocial.kt`, `LaneAudioProvider.kt`, `ui/screens/lane/`, Lane-правки в `FriendsHub`, `AudioFallbackEngine`, `MusicSourcesSettings`, `PlayerMenu`, строках). Если в Android-файле, который переносишь, есть ветки Lane — их пропускать. |
| Р7 | **Невыпущенные коммиты учитывать**: и 5 невыпущенных iOS-коммитов (этап A), и коммиты Android после релиза `v2.4.0` (этап D). Незакоммиченную доводку Satanic в Android (`MonoThemes.kt`, `SatanicThemeConfig.kt`, `AppIntro.kt`, `*_dusk.webp`) переносить только после того, как её закоммитят. |

**Про iPhone X и iOS 10** (вопрос владельца):
- **iPhone X (10)** — уже поддерживается: он, как и iPhone 8, обновляется максимум до iOS 16. Отличие только в экране
  (вырез, полоска «домой», 375×812 pt) — проверяется в симуляторе на моделях с вырезом (раздел 3.3). Отдельной работы не нужно.
- **iOS 10** — практически нельзя: приложение целиком на SwiftUI (нужна iOS 13+), GRDB 7, Nuke 12, async/await,
  CryptoKit, WebSocket — всё от iOS 13; Xcode 26 вообще не собирает под iOS ниже 12. Это была бы вторая программа
  на UIKit под старый Xcode. iOS 10 — потолок только у iPhone 5/5c (32-бит). Не делаем.

---

## 2. Что изменилось относительно старых документов

| Было (`IOS_BUILD_PROMPT.md`, `PROGRESS.md`) | Теперь |
|---|---|
| Минимум iOS 14, `NavigationView` без `NavigationStack` | Минимум iOS 15; `NavigationStack` на 16+ через обёртку (раздел 4.1) |
| «Симулятора нет», установка через Sideloadly | Симулятор iOS 26.5 на VM (`SIMULATOR.md`); установка `scripts/install.ps1` (подпись `plumesign` на ПК) |
| «Не пушь без просьбы» / 19.11 «не пушить» | Пушить и выкладывать каждую сборку (Р3) |
| Своя нижняя панель-капсула на iOS 14–25 | Системная панель вкладок (Р2, раздел 4) |
| Опись `spec/FEATURES.md` с Android 2.2.5 | Дополнять функциями 2.3.0, 2.4.0 и коммитов после него (этап F) — `spec/` можно менять только в этой части |

---

## 3. Окружение: VM с Xcode, iPhone 8, симулятор — что где проверять

### 3.1. Матрица проверки
| Что | Где | Чем |
|---|---|---|
| **iOS 16** — всё целиком: звук, фон, экран блокировки, сеть, входы в аккаунты, чаты с Android-другом, скачивание, «Файлы», микрофон | **iPhone 8 (iOS 16.7.16), USB к ПК** | `python ios/scripts/devices.py …` |
| **iOS 26+** — раскладка, что экраны открываются, кнопки на местах и нажимаются, ничего не налезает. **Стекла не видно** (на VM нет Metal) — это нормально, о красоте стекла не судим | **Симулятор «Drxwnify-26» (iOS 26.5) на VM** | `ios/scripts/sim.ps1 build/shot/url/snap/cmd` |
| **Другие размеры экрана** — маленький с кнопкой «домой» (375×667) и с вырезом (как iPhone X, 390×844 и больше) | Симулятор: создать устройства на том же рантайме iOS 26.5 (раздел 3.3) | `sim.ps1 cmd "xcrun simctl create …"` |
| **iOS 15 и 17–25** — та же классическая ветка, что iOS 16 | По возможности рантайм iOS 18 в симуляторе (раздел 3.3); иначе — сборка + проверка `#available` на ревью | `sim.ps1` |
| **320×568** («Увеличенный» масштаб iPhone 8) | iPhone 8: Настройки iOS → Экран и яркость → Масштаб (просит владельца, раз в веху) | `devices.py` |
| **Эталон поведения** — Android-версия | Android-телефон владельца TECNO по USB или Wi-Fi-отладке | `devices.py android …`, `devices.py compare <экран>` |
| Логика без интерфейса (форматы, Nostr, протоколы) | VM, проверки под macOS | `ios/scripts/test.ps1 -Sync` |

### 3.2. VM macOS с Xcode (сборка)
- VM — Docker `dockur/macos`, конфиг `D:\macos\compose.yml` (обычно **RAM_SIZE 6G, CPU_CORES 4** — так велел владелец,
  на ПК параллельно собирается Rust-проект и бывают игры). Xcode 26.6, macOS 15.8.3.
- Запуск: `powershell -ExecutionPolicy Bypass -File D:\macos\start-docker.ps1` (только этот скрипт; голый exe Docker падает).
  Ждать загрузку macOS несколько минут. Экран VM (http://127.0.0.1:8006) **не открывать** — медленный и крадёт фокус.
- Доступ только по SSH (ключ без пароля; системный `C:\Windows\System32\OpenSSH\ssh.exe`):
  `ssh -i D:\macos\ssh\id_ed25519 -p 2222 -o UserKnownHostsFile=D:\macos\ssh\known_hosts georgefloyd@127.0.0.1`
- **Сборка телефона:** `powershell -ExecutionPolicy Bypass -File ios\scripts\build.ps1` → `ios\out\Drxwnify-<версия>.ipa`,
  лог `ios\out\last-build.log`. Запускать **в фоне**, 15–25 мин; итог — строка «ГОТОВО» / `error:`. Одна сборка за раз.
- **Проверки логики:** `powershell -ExecutionPolicy Bypass -File ios\scripts\test.ps1 -Sync` → «ALL TESTS PASSED».
  Новые файлы логики добавлять в `scripts/host-test.sh`.
- Подводные камни: сложные выражения Swift компилятор на VM разбирает минутами — писать по шагам с явными типами;
  каталог ассетов на VM не собирается — картинки файлами; перед Release-сборкой выключить симулятор
  (`sim.ps1 cmd "xcrun simctl shutdown all"`).
- **После работы VM выключать**: `docker compose -f D:\macos\compose.yml stop` (если завис — выключить macOS изнутри, `SIMULATOR.md`).

### 3.3. Симулятор iOS 26 (раскладка) — подробно в `SIMULATOR.md`
- Требует **VM 10 ГБ**: перед сеансом поменять в `compose.yml` `RAM_SIZE` на `"10G"` (ядра можно 6), перезапустить VM;
  **после сеанса вернуть `6G` / `4`** и выключить VM. Потолок WSL уже 13 ГБ (`%USERPROFILE%\.wslconfig`).
- Сеанс: `sim.ps1 build` (синхронизация + Debug-сборка + установка) → `sim.ps1 shot <экран> [имя]` → картинки в
  `ios\out\sim\`, смотреть их Read-ом. Экран чёрный → `sim.ps1 snap <экран>`. Шаги через «+»: `album:<id>+menu`.
  Ссылки: `sim.ps1 url "drxwnify://…"`.
- simctl — **только** через `sim.ps1 cmd` (GUI-сессия, `~/bin/drx-gui`), не голым ssh.
- **Доп. устройства** (один раз, тот же рантайм, без загрузок):
  `sim.ps1 cmd "xcrun simctl create Drx-SE 'iPhone SE (3rd generation)' com.apple.CoreSimulator.SimRuntime.iOS-26-5"` и
  `sim.ps1 cmd "xcrun simctl create Drx-16e 'iPhone 16e' com.apple.CoreSimulator.SimRuntime.iOS-26-5"`
  (имена типов уточнить `xcrun simctl list devicetypes`). Во всех режимах `sim.ps1` устройство выбирается параметром
  `-Device` (по умолчанию `Drxwnify-26`).
- **Рантайм iOS 18** (для ветки 17–25) — ~8 ГБ загрузки ручным способом из `SIMULATOR.md`; **перед загрузкой спросить владельца**.
  iOS 15 в Xcode 26, скорее всего, не ставится — не тратить на это время.
- Первая загрузка симулятора после перезапуска VM — до 20 мин; приложение стартует 10–20 с.

### 3.4. iPhone 8 по USB (всё по-настоящему) — подробно в `DEVICES.md`
- На ПК: служба «Apple Mobile Device Service», pymobiledevice3 в `D:\tools\pmd3`, образ разработчика `D:\tools\ddi`.
  На телефоне стоит **WebDriverAgent** (раннер, собранный нами) — через него нажатия, свайпы, ввод и список кнопок.
- Быстрый старт:
  ```
  python ios/scripts/devices.py wda status        # ready: True — можно работать
  python ios/scripts/devices.py wda start         # если не запущен
  python ios/scripts/devices.py ios open home     # открыть экран без нажатий (DRX_SCREEN) + скриншот
  python ios/scripts/devices.py ios buttons       # кнопки экрана с готовыми командами tap X Y
  python ios/scripts/devices.py ios tap 683 84    # нажать (пиксели скриншота 750×1334) + скриншот
  python ios/scripts/devices.py ios swipe 375 1000 375 300
  python ios/scripts/devices.py ios back | type текст | shot
  python ios/scripts/devices.py compare <экран>   # Android и iPhone рядом → ios/out/compare/<экран>.png
  ```
  После каждого действия смотреть `ios/out/compare/ios-now.png`. Владелец может сам трогать телефон —
  **перед каждым нажатием свежий скриншот**.
- Экраны `DRX_SCREEN` — `RootView.runDebugScreen` (`home|search|library|player|settings|integrations|together|stats|history|concerts|newreleases|recognition|recognitionhistory|cache|localfiles|import|soundcloudimport|alarm|youtube|sponsorblock|sources|spectrum`,
  `search:<запрос>`, `library:<фильтр>`, `track:<id>`, `album:<id>`, `localalbum:<id|first>`, `artist:<id>`, `playlist:<id>`, `friendlikes:<pubkey>`). **Каждый новый экран добавлять туда**
  и в `SCREENS` в `devices.py` (пара «маршрут Android → DRX_SCREEN»), иначе его не проверить без нажатий.
- Установка сборки: `powershell -ExecutionPolicy Bypass -File ios\scripts\install.ps1` (подпись `D:\tools\plume\plumesign.exe`,
  сам закрывает приложение перед установкой — иначе установка молча висит). Подпись живёт 7 дней.
- WDA перестал запускаться (`didFailToBootstrap`) — истекла подпись: `devices.py wda install`, потом `wda start`.
  После перезагрузки iPhone — смонтировать DDI (таблица в `DEVICES.md`). «Enable UI Automation» требует подтверждения
  на телефоне — попросить владельца.
- Accessibility-нажатия pymobiledevice3 **не использовать** (оставляют зелёную рамку).
- Журнал приложения: `python -m pymobiledevice3 syslog live` с фильтром `Drxwnify` (`PYTHONPATH=D:\tools\pmd3`).

### 3.5. Сосуществование с владельцем и другими сессиями
- **Не красть фокус**: всё из консоли, окна не открывать (владелец играет). Перед любыми нажатиями на ПК —
  `Get-Process -Name 'r5apex*'` (Apex); если игра идёт — работать без ввода.
- Перед запуском VM: свободная память ≥ 10 ГБ для 6G и ≥ 14 ГБ для 10G
  (`(Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory/1MB`). Мало — не запускать, работать с кодом.
- Другие сессии параллельно меняют `android/` и пишут Rust-проект: в `android/` **только читать**, Gradle не запускать.
- В `ios/` в один момент пишет **один агент** (общие файлы `RootView.swift`, `SettingsScreen.swift`, `TrackMenuSheet.swift`).
- Windows PowerShell 5.1 ломает UTF-8: исходники не гонять через `Get-Content`/`Set-Content` — только Edit/Write или Python.

### 3.6. Как устроен цикл сборки и релиза (Р3)
1. Пачка правок (несколько экранов) → `test.ps1 -Sync` (если трогалась логика) → поднять `MARKETING_VERSION` и
   `CURRENT_PROJECT_VERSION` в `project.yml` → `build.ps1`.
2. `install.ps1` → проверка на iPhone (`devices.py`), раскладка iOS 26 (`sim.ps1`) — по чек-листу вехи.
3. Коммит **только файлов `ios/`**, которые менял агент (`git add <файлы>`, никогда `-A`), сообщение
   `<версия>: <что сделано>`.
4. `git grep -nE "ghp_|sk-|BEGIN (RSA|EC|OPENSSH)|api_key|secret" -- . ':!*.md'` — в публичный репозиторий не должно уйти ни одного секрета;
   `secrets.xcconfig` в `.gitignore` (ключ Last.fm).
5. Заметки `release-notes/<версия>.md` по-русски: что нового, что проверить, ограничения.
6. `powershell -ExecutionPolicy Bypass -File ios\scripts\release.ps1` — пуш ветки `ios`, тег `v<версия>`, релиз с `.ipa`.
7. Обновить `PROGRESS.md`, галочки здесь, при необходимости `DECISIONS.md`/`KNOWN_ISSUES.md`.

---

## 4. Системный интерфейс — как делать (Р1, Р2, Р5)

Все различия веток держать в одном месте — `UI/Common/AdaptiveChrome.swift` (`AdaptiveOS.isLiquidGlass` и обёртки).
Экраны пишутся один раз. `#if compiler(>=6.2)` вокруг API iOS 26 оставить (сборка старым Xcode не ломается).

### 4.1. Каркас (обе ветки)
- **Вкладки**: системный `TabView` — Главная / Поиск / Библиотека (как сейчас 3 вкладки, «Вместе» и настройки —
  кнопками в шапке, как на Android). Своя капсула `CapsuleTabBar`/`BottomChrome` и сигналы `TabRootSignal`/`ChromeSignal`
  из `UI/RootView.swift` — убрать после перехода.
- **Панель вкладок видна на деталях** (альбом, артист, плейлист), как в Apple Music; прячется в чате и полноэкранном
  плеере: iOS 16+ `.toolbar(.hidden, for: .tabBar)`, iOS 15 — `UITabBarController` через мост (`UIKitBridges.swift`).
- **Мини-плеер**: iOS 15–25 — полоска над панелью вкладок (системный материал, как Apple Music 15/16), отступ списков
  через `safeAreaInset(edge: .bottom)`; iOS 26 — `.tabViewBottomAccessory` (уже есть), вид по
  `@Environment(\.tabViewBottomAccessoryPlacement)` (свёрнутый/развёрнутый).
- **Навигация**: iOS 16+ `NavigationStack` (нужен путь для ссылок и `DRX_SCREEN`), iOS 15 — `NavigationView` со
  `.navigationViewStyle(.stack)`; одна обёртка `AdaptiveNavigation`. Большие заголовки (`.navigationBarTitleDisplayMode(.large)`
  на корнях вкладок, `.inline` на деталях), кнопки шапки — `ToolbarItem`.
- **Полноэкранный плеер** — `fullScreenCover` с жестом вниз (как Apple Music), кнопки SF Symbols, AirPlay `AVRoutePickerView`,
  громкость `MPVolumeView`; вариант «AIMP-полоски» — настройкой, как на Android.
- **Темы**: «Стандартная» — системные цвета (`.systemBackground`, `.label`, акцент — цвет основного аккаунта:
  Spotify зелёный, Яндекс жёлтый, ВК синий, YouTube красный). Остальные темы красят фон контента и акцент, **системные
  контролы и панели не подменяют**.

### 4.2. Компоненты — замена своих на системные
| Где | Системный компонент |
|---|---|
| Поиск (вкладка, внутри плейлиста, «Любимых», истории, библиотеки) | `.searchable` + `searchSuggestions` (16+) для истории и подсказок; на iOS 26 вкладка поиска `Tab(role: .search)` |
| Меню «⋯» трека (≈72 пункта Android) | `Menu` с `Section` и подменю: «Воспроизведение» (далее/в очередь/радио), «Добавить ▸» (плейлист/лайк/аккаунт), «Скачать ▸», «Поделиться ▸» (ссылка/файл/в чат/QR), «Перейти ▸» (альбом/исполнители), «Звук ▸» (версия/источник/контроль аудио/эквалайзер), «Ещё ▸» (инфо, видео, текст, запрет, удалить). Длинное нажатие на строку — `contextMenu` с превью трека. Редкие сложные окна (информация, версии, контроль аудио) — листами |
| Меню альбома/плейлиста/артиста, сортировки | `Menu` в `ToolbarItem`; сортировка — `Picker` внутри `Menu` с галочкой |
| Листы | `.sheet` + `.presentationDetents([.medium, .large])` (16+), на 15 — `UISheetPresentationController` через мост; подтверждения — `.confirmationDialog`; ошибки — `.alert` |
| Строки списков | `.swipeActions` (в очередь / лайк / удалить), `.refreshable` (обновление медиатеки, «Вместе», чатов) |
| Выделение треков | `EditButton`/режим выделения `List(selection:)` с панелью действий внизу (`ToolbarItemGroup(placement: .bottomBar)`) вместо отдельного листа |
| Настройки | `List` `.insetGrouped`: `Toggle`, `Picker` (`.menu` или переход на список вариантов), `Stepper`, `Slider`, `Section(footer:)` с пояснениями — как приложение «Настройки»; значки групп в цветных скруглённых квадратиках (SF Symbols) |
| Фильтры (фишки) | Горизонтальные капсулы оставить (так делает Apple Music); 2–4 взаимоисключающих — `Picker(.segmented)` |
| Пустые экраны | iOS 17+ `ContentUnavailableView`, на 15–16 — такой же вид своей вёрсткой |
| Шрифты | Dynamic Type (`.font(.body)` и т. п.), без жёстких размеров; всё влезает на 320×568 |

### 4.3. Только iOS 26+
- `TabView` на новом API `Tab(...)`; `.tabBarMinimizeBehavior(.onScrollDown)`.
- Стекло даёт система тулбарам, панели вкладок, листам и меню — **не закрашивать фон под панелями** цветом темы;
  фон темы — только у контента; у прокручиваемых списков `scrollEdgeEffectStyle`.
- `.glassEffect` (через `AdaptiveGlassCapsule`/`AdaptiveGlassContainer`) — только своим плавающим кнопкам:
  кнопки плеера, «вниз» в чате, «перемешать».
- Переход обложка → альбом/плеер — `navigationTransition(.zoom)` + `matchedTransitionSource` (iOS 18+).

### 4.4. Готово, когда
- На iPhone 8 и в симуляторе iOS 26 (Drxwnify-26, Drx-SE, Drx-16e) каждый экран раздела 5 открывается, ничего не
  налезает и не обрезается, мини-плеер не закрывает последние строки, клавиатура не закрывает поле ввода в чате.
- Ни одной своей нижней панели, своего поля поиска и своего листа-меню там, где есть системный аналог.

---

## 5. Паритет: экраны Android → iOS (чек-лист сверки)

Метод на каждый экран: `devices.py compare <экран>` (или `compare -a <маршрут Android> -i <DRX_SCREEN> <имя>`) →
выписать **недостающие функции и сломанное поведение** (не порядок и не формулировки) → правка в пачку → сверить снова.
Пункты меню и настроек — по `spec/FEATURES.md` (раздел 2 — меню, раздел 10 — настройки) и коду Android по ссылкам.
✅ есть · ◐ есть, сверить/доделать · ❌ нет · 🚫 на iOS невозможно.

### 5.1. Экраны
| Android (маршрут / файл) | iOS | Статус, что сделать |
|---|---|---|
| Главная `HomeScreen`, `home/*` | `HomeScreen`, `Home/*` | ◐ кубик 2.4.0 (весь вкус: лайки+исполнители+прослушанное, старт за 2 с, малоизвестные треки; обложки рядом из вкуса, включённая играет дальше похожих); главная следует за основным аккаунтом (ВК/Яндекс/YTM); главная новичка (Р4) |
| `charts_screen` | — | 🚫 не делать (Р4) |
| `new_release` | `NewReleasesScreen` | ✅ 0.12.10 |
| `mood_and_genres`, `GenreScreen` | `GenreScreen` | ◐ сверить |
| `explore`, `browse/{id}`, `youtube_browse`, `online_playlist`, `artist/{id}/items` (YouTube Music) | — | ❌ нужны для YouTube Music основным аккаунтом (этап D) |
| Поиск `search/*`, `OnlineSearchResult`, `SourceSearchResult`, `LocalSearchScreen` | `SearchScreen`, `SourceSearch`, `YtmCatalog` | ◐ прямой поиск по источникам перенесён (ждёт сборки); локальный поиск по библиотеке; очередь из найденных треков (2.4.0); YouTube Music: песни, видео, альбомы, артисты и плейлисты перенесены (ждут сборки); подкасты — этап F |
| `recognition`, `recognition_history` | `RecognitionScreen` | ◐ новое, проверить (этап A) |
| Библиотека `LibraryScreen`, `SpotifyLibraryScreen`, `library/*` | `LibraryScreen`, `LibrarySections`, `LocalScreens` | ◐ вкладки других аккаунтов, сортировка/фильтр по году и пометки «нет в аккаунте» есть; локальные альбомы добавлены (ждут сборки) |
| `LibraryPodcastsScreen`, `online_podcast` | — | ❌ подкасты (YouTube) |
| `spotify_folder`, `spotify_liked_songs`, `spotify_playlist`, `spotify_album`, `spotify_artist` | `SpotifyDetailScreens` | ◐ сверить |
| `local_playlist`, `auto_playlist`, `top_playlist`, `cache_playlist` | `LocalPlaylistScreen`, `LocalTrackListScreen`, `CachePlaylistScreen` | ◐ обложка своего плейлиста из фото (`CoverPickerDialog`, `CustomThumbnailMenu`; на iOS `PHPickerViewController`) ❌ |
| `CollabPlaylistScreen` — общие плейлисты (2.4.0) | — | ❌ этап D |
| Альбом `AlbumScreen`, `SpotifyAlbumScreen` | `SpotifyAlbumScreen` | ◐ дубли, кэш без сети — сверить |
| Артист `ArtistScreen`, `SpotifyArtistScreen`, `artist/{id}/songs`, `artist/{id}/albums` | `SpotifyArtistScreen` | ◐ «Показать всё» → дискография ❌ (этап D) |
| `artist_discography` (2.4.0) | — | ❌ этап D |
| Несколько исполнителей у трека (2.4.0) | — | ❌ этап D |
| ВК `vk_playlist`, `vk_go`, `VkScreens` | `VkPlaylistScreen`, `VkLibrarySection` | ◐ сверить |
| `drxw_reviews` | `ReviewsSection` | ◐ сверить |
| `concerts` | `ConcertsSection` | ◐ Telegram-афиши и уведомления — новое (этап A) |
| `history` | `HistoryScreen` | ✅ сверить после 2.4.0 |
| `stats`, Wrapped, `MonthReviewStory` | `StatsScreen`, `WrappedScreen`, `UI/Story` | ◐ итоги ВК ❌; порог итогов месяца понижен (2.4.0) |
| «Вместе» `TogetherScreen`, `friends`, `friends/privacy`, `PortraitUi`, `FriendLikesScreen` | `TogetherScreen`, `FriendScreen`, `MyProfileScreen`, `PortraitSection`, `FriendLikesScreen` | ◐ «слушает сейчас» гаснет; друзья по активности |
| Чаты `chats`, `ChatScreens`, `ChatInteractions`, `ChatMusicPicker` | `ChatScreen`, `ChatExtras`, `ChatMusicPicker` | ◐ всё как в Telegram (пузыри, плашки дат, «новые сообщения», кнопка вниз со счётчиком, цитата с переходом, правка, меню с реакциями, двойной тап, свайп-ответ); стикер в ответ — в одном пузыре с цитатой; стикеры по частоте; строка ввода не закрывает сообщения (2.4.0) |
| `listen_together_from_topbar`, `ListenTogetherScreen` | вкладка в `TogetherScreen` | ◐ новое, проверить с Android (этап A) |
| `suggest`, `DeveloperReplySheet` | `SuggestionsScreen`, `SuggestionReplySheet` | ✅ сверить |
| `soundcloud_import`, `ImportPlaylistScreen`, `CsvColumnMappingDialog` | `ImportScreens`, `SoundCloudImportScreen` | ◐ импорт CSV с выбором колонок ❌ |
| Плеер `Player.kt`, `PlayerMenu`, `QueueMenu`, `LyricsMenu` | `PlayerScreen`, `QueueScreen`, `TrackMenuSheet`, `LyricsView` | ◐ свой текст / другая версия текста ❌; круглая обложка: тап открывает, края — перемотка; стрелка «версия лучше»; отмена скачивания в плеере |
| Диалоги `AudioSourceDialog`, `TrackVersionDialog`, `VideoClipDialog` | `SourcePickerScreen`, `VideoClipSheet` | ◐ сверить |
| Меню `SongMenu`, `AlbumMenu`, `ArtistMenu`, `PlaylistMenu`, `SelectionSongsMenu`, `Spotify*Menu`, `SpotifyPlaylistPinMenu`, `SourceTrackMenu`, `AddToPlaylistDialog*`, `YouTube*Menu` | `TrackMenuSheet`, `CollectionMenu`, `TrackSelectionSheet`, `AddToPlaylistSheet` | ◐ каждый пункт по FEATURES раздел 2 (перевод в системные меню — этап B) |
| Эквалайзер `equalizer/*` | `EqualizerSheet` | ◐ на HLS-треках (этап A) |
| `CrashActivity` | — | ❌ экран/лог вылета (этап D, «Логи приложения») |
| `login` (YouTube) | `YouTubeLoginScreen` | ◐ новое (этап A) |

### 5.2. Настройки — каждая плашка
Пройти **каждый** экран `android/.../ui/screens/settings/` против iOS. Ключи — `constants/PreferenceKeys.kt`; в iOS
`Storage/Prefs/PreferenceKeys.generated.swift` **перегенерировать** `python -I ios/scripts/gen_prefkeys.py` под текущий Android
(имена ключей совпадают — копия Android восстанавливается на iPhone). Скрипт читает рабочую копию, где лежит незакоммиченный
ключ Lane, — ключи с `Lane` в имени из результата убрать.

| Android | iOS | Что сделать |
|---|---|---|
| `SettingsScreen` | `SettingsScreen` | все группы есть, вид `insetGrouped` |
| `AppearanceSettings`, `ThemeScreen`, `AppThemePicker` | `AppearanceSettingsScreen` | темы (этап E), значок, каждый переключатель вида |
| `PlayerSettings`, `SponsorBlockSettings` | `PlayerSettingsScreen`, `SponsorBlockSettingsScreen` | каждый пункт; пресеты Авто/Скорость/Качество |
| `ContentSettings`, `RomanizationSettings` | `ContentSettingsScreen` | романизация отдельным экраном |
| `PrivacySettings` | `PrivacySettingsScreen` | ✅ 0.12.10, сверить |
| `StorageSettings` | `StorageSettingsScreen` | кэш, лимиты, очистка |
| `BackupAndRestore` | `BackupScreen` | предпросмотр аккаунта YouTube, «сбросить авторизацию» |
| `UpdaterSettings`, `ChangelogScreen`, `AboutScreen` | `AboutScreen`, `ChangelogScreen` | проверка версии по релизам `slvx666/drxwnify_IOS` + ссылка; QR |
| `AiSettings` | `AiSettingsScreen` | сверить |
| `AlarmSettings` | `AlarmSettingsScreen` | новое (этап A) |
| `MessagesSettings` | `MessagesSettingsScreen` | сверить |
| `DonateScreen` | — | ❌ этап D |
| `integrations/IntegrationScreen` | `IntegrationsScreen` | все карточки, статусы «Подключено» |
| `integrations/MusicSourcesSettings` + `sources/log` | `MusicSourcesScreen` | журнал поиска звука ❌; Qobuz/Soulseek; **пункты Lane не переносить** |
| `integrations/SpotifySettings`, `SpotifyPreloadScreen` | `SpotifyAccountScreen` | предзагрузка ❌ |
| `integrations/AccountScreens`, `AccountLoginScreens`, `account_setup`, `AccountTransfer`, `account_push_local` | `AccountCommonSection`, `AccountTransferScreen`, `*LoginScreen` | экран при смене основного аккаунта (`account_setup`) ❌; прогресс создания плейлистов ❌ |
| `integrations/ServiceStatsScreen`, `AppStatsScreen` | `ServiceStatsScreen`, `AppStatsScreen` | + итоги ВК |
| `integrations/LastFMSettings` | `LastFMSettingsScreen` | сверить |
| `integrations/ListenTogetherSettings` | — | ◐ настройки комнат (сервер, имя) отдельным экраном |
| `integrations/YouTubeIntegrationScreen`, `YouTubeAccountSection` | `YouTubeLoginScreen` | переключатель «основной аккаунт» (этап D) |
| `integrations/VkCaptchaDialog`, `PhoneNumberInput` | `VkLoginScreen` | капча (этап A), номер с кодом страны |
| `DiscordSettings`, `DiscordLoginScreen`, `AndroidAutoSettings` | — | 🚫 не показывать |

### 5.3. Чего не будет на iPhone (показывать честно, с заменой)
| Android | Почему | Замена |
|---|---|---|
| Пуш-уведомления (FCM) | бесплатная подпись — без APNs | `BGAppRefreshTask` + локальные уведомления (уже для чатов); push-токен не публиковать |
| Виджеты | App Group не выдаётся бесплатному Apple ID | нет |
| Android Auto, Discord, плитка быстрых настроек | платформа | нет (CarPlay требует разрешения Apple) |
| Самообновление APK | запрет iOS | проверка версии на GitHub + ссылка |
| ShazamKit | сервис App ID | своя подпись Shazam (`f7e9bd9`) |
| Релеи/сокеты в фоне | iOS усыпляет | связь на экране + фоновая проверка |

---

## 6. Этапы с галочками

Версии — ориентир; одна веха = 1–2 сборки. Каждая веха заканчивается циклом 3.6 (сборка → проверка → коммит → релиз).

### Этап A — невыпущенное iOS → `0.13.0`
В ветке `ios` 5 коммитов от 23.11.2026, не выложены и на телефоне не проверены; версия `0.12.10` тоже не выложена
(последний релиз `v0.12.9`). `out/Drxwnify-0.12.10.ipa` собран до последнего коммита — пересобрать.
- [x] Сборка с HEAD, ошибки и предупреждения из `last-build.log` разобрать; `test.ps1 -Sync` зелёный.
- [x] `dbf5906`: плеер/мини-плеер на iOS 16 целы; SponsorBlock пропускает сегмент; спектрограмма строится; ID3-теги в
      экспорте MP3 (открыть файл в «Файлах»); журнал аудио пишется.
- [ ] `ebd684d`: YouTube играет без входа и со входом; PoToken не вешает интерфейс; отказ BotGuard = честный «нет» источника.
- [ ] `07d09c3`: Qobuz находит FLAC и играет; Soulseek ищет и качает (не работает — за «beta» и в `KNOWN_ISSUES.md`);
      капча VK проходит; эквалайзер на треке VK (HLS → файл); фоновая загрузка переживает сворачивание.
- [ ] `1ff1b6e`: импорт своих файлов из «Файлов»; плейлист кэша; папки Spotify; смена значка; будильник (честно
      подписать ограничения iOS).
- [ ] `f7e9bd9`: комната «Слушать вместе» с Android-другом; лайки друга плейлистом; стикеры в поле ввода картинками;
      уведомление о концерте; распознавание с микрофона (разрешение, результат, история).
- [ ] Сломанное починить; невозможное — за переключатель + `KNOWN_ISSUES.md`.
- [ ] Цикл 3.6: версия `0.13.0`, релиз (этим же пушем уходят 5 коммитов и `0.12.10`).

### Этап B — системный интерфейс → `0.14.0`
- [x] `project.yml`: iOS 15.0; убрать ветки `#available(iOS 15)` и всё только для 14.
- [ ] Каркас 4.1: системный `TabView`, мини-плеер над панелью / accessory на 26, `AdaptiveNavigation`, большие заголовки,
      панель прячется в чате и плеере; удалить `CapsuleTabBar`/`BottomChrome` и их сигналы.
- [ ] Поиск `.searchable` во всех местах из 4.2.
- [ ] Меню «⋯» (трек, альбом, плейлист, артист, очередь) — системные `Menu`/`contextMenu` с подменю; **ни одного пункта
      Android не потерять** (сверить списком с FEATURES раздел 2).
- [ ] Листы с detents, `confirmationDialog`, `swipeActions`, `refreshable`, выделение через `List(selection:)`.
- [ ] Все экраны настроек — `insetGrouped` с системными контролами.
- [ ] iOS 26: `Tab` API, `tabBarMinimizeBehavior`, accessory по placement, без закраски под панелями, zoom-переход.
- [ ] `sim.ps1`: параметр `-Device`; созданы Drx-SE и Drx-16e.
- [ ] Проверка 4.4 на iPhone 8 и трёх симуляторах; скриншоты в `out/compare/`, `out/sim/`.
- [ ] Цикл 3.6.

### Этап C — сверка существующих экранов и настроек → `0.15.0`
- [ ] Каждая строка 5.1 со статусом ◐ — `compare`, доделать недостающее.
- [ ] Каждая строка 5.2 — каждая плашка Android есть на iOS (кроме 🚫); `gen_prefkeys.py` перегенерирован.
- [ ] Меню трека: все пункты FEATURES раздел 2 работают (не только видны).
- [ ] Цикл 3.6.

### Этап D — Android 2.4.0 и коммиты после него → `0.16.0`–`0.18.0`
Сначала составить `ios/PORTING-2.4.md`: `git -C ../android log --oneline v2.3.0..HEAD` (без `chore(spotify)` и без Lane) →
по каждому коммиту «файлы Android → файлы iOS → статус». Затем:

**Лайки и аккаунты (коммиты после v2.4.0, память владельца «likes-policy») → `0.16.0`**
- [ ] Лайки только с **основным** аккаунтом; Spotify-синхронизация выключена, если Spotify не основной; между сервисами
      ничего не переносится (`82934af`, `6514683`).
- [ ] **Один лайк на песню**: сингл и альбомная версия — одно сердце; лайк одной версии лайкает только её; снятие снимает
      все версии; двойные лайки Spotify показывать одной строкой (`SongKey`, `LikedView`, `24e5d66`, `afbffa8`).
- [ ] Локальные лайки (ВК/SoundCloud/Soulseek/YouTube) ищутся в основном каталоге: нашлось — лайк там, копия в «Локальные»
      и играет, если звучит лучше; нет — повтор раз в месяц или после смены основного (`LocalLikes`, `e7cf2bf`).
- [ ] Кэш лайков читает сохранённый список, а не аккаунт каждый раз (`019428a`); синхронизация читает весь список (`d58252d`).
- [ ] **YouTube Music основным аккаунтом** (`5767aaf`, `c179033`, `cd39296`, Android `catalog/YtmCatalog.kt`): id трека — 11 символов,
      альбомы/артисты/плейлисты `ytm_<browseId>`; «связан» = cookie с SAPISID; переключатель «основной» на странице YouTube;
      один пункт «Любимые»; лайки нового основного читаются сразу. iOS: `Catalog/YtmCatalog.swift` по образцу `VkCatalog.swift`
      + экраны browse/explore/плейлист/артист YouTube из 5.1.
- [ ] Яндекс/ВК основным — лайки аккаунта в общий список (`SyncUtils.executeSyncMainLikedSongs`).
- [ ] Очередь и звук: трек без источника уходит из очереди до своей очереди (`14a4ff4`); доигравший до конца файла не
      перезапрашивается (`9b089a8`); каждая пауза/возобновление с причиной в журнале (`e8693d4`).

**Функции 2.4.0 → `0.17.0`**
- [ ] Дискография исполнителя: все релизы, фильтр и сортировка, лайк и скачивание у каждого, выделение треков из разных релизов.
- [ ] Несколько исполнителей у трека: нажатие — список, каждого можно открыть.
- [ ] Свой текст песни / другая версия — в «⋯» плеера; вшивание текста в скачанные (MP3 ID3 `USLT`, M4A `©lyr`).
- [ ] Логи приложения в настройках: вылеты (обработчик исключений/сигналов, MetricKit), ошибки воспроизведения,
      оборвавшиеся треки — одним файлом через «Поделиться».
- [ ] Итоги ВК по «Моей музыке»: добавления по месяцам, любимые исполнители.
- [ ] «Поддержать проект» — CloudTips ссылкой (Safari).
- [ ] Новые стикеры и новый значок (ассеты из `android/app/src/main/assets/stickers`, иконка Android).
- [ ] Поведение 2.4.0: YouTube без разрывов, обрыв сети не останавливает трек; версия не меняется сама в «Авто»/«Скорость»
      (стрелка «лучше»), скачивается лучший битрейт; «Добавить в очередь» — после альбома/плейлиста, а не за рекомендациями;
      радио не кончается; мини-плеер не мигает при переходах; трек не перескакивает под конец; музыка не встаёт с
      выключенным экраном при восстановлении после ошибки; скачивание одного трека из мини-плеера не качает альбом;
      трек без длительности перекачивается; отправка альбома файлами не обрывается при закрытии окна;
      «Альбомы, до которых не дошли руки» без прослушанных; тексты строже (чужие не подставляются).

**Общие плейлисты → `0.18.0`**
- [ ] `CollabPlaylistScreen`: создать, пригласить, гости добавляют треки, у владельца играют по очереди от каждого,
      без повторов и потерь. Протокол — байт-в-байт как Android (Nostr + опубликованный JSON плейлиста; см. Android `friends/`, `playlist/CollabPlaylistScreen.kt`).
      Проверка — живьём с Android-телефоном в обе стороны.
- [ ] Замена пушей: фоновая проверка заявок в общие плейлисты и чатов + локальные уведомления.

### Этап E — темы → `0.19.0`
- [ ] Недостающие пресеты Android `ui/theme/AppThemes.kt`: **Monochrome**; экспериментальные **Satanic** (день, сумерки, ночь —
      одна «бумага» на всех экранах, панели и кнопки как мини-плеер, без экрана желтее другого), **Gothic**, **Street**,
      **Breakcore** — палитры, фоны (`android/app/src/main/assets/*/backgrounds/*.webp`), декорации (`ThemeDecorations.kt`,
      `MonoDecorations.kt`), шрифты. Satanic — только после коммита доводки в Android (Р7).
- [ ] Экран выбора темы группами «Основные» / «Экспериментальные» (как `ThemeScreen`/`AppThemePicker`).
- [ ] Темы не ломают системное стекло на iOS 26 (4.3).

### Этап F — остаток и опись → `0.20.0`
- [ ] Подкасты; обложка плейлиста из фото; импорт CSV с колонками; предзагрузка Spotify; `account_setup`; прогресс
      создания плейлистов; журнал поиска звука; настройки комнат «Слушать вместе».
- [ ] `spec/FEATURES.md`: дописать функции 2.3.0, 2.4.0 и коммитов после него (новые ID, старые не менять); колонку iOS
      привести к «сделано / частично / нет».
- [ ] Резервная копия Android → iPhone после всех изменений (проверить версию схемы `song.db` в Android `db/MusicDatabase.kt`).

### Этап G — сквозная сверка с владельцем → `0.21.0+`
- [ ] Обход всех экранов парами (`devices.py compare`), список замечаний владельца → пачки правок.
- [ ] 320×568 и крупный шрифт; светлая/тёмная тема; iOS 16 (телефон) и iOS 26 (симулятор, три размера).
- [ ] Финальная запись в `PROGRESS.md`: что сделано, что 🚫 и почему.

---

## 7. Отчёт агента в конце каждой сессии
1. Какие галочки закрыты, версия и ссылка на релиз.
2. Короткий чек-лист владельцу «что попробовать на телефоне».
3. Что дальше (следующая галочка). Если лимит на исходе — сначала обновить этот файл и `PROGRESS.md`.
4. VM выключена, `compose.yml` возвращён на 6G/4.
