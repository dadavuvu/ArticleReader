# ArticleReader

Flutter app (Android only) that reads DCInside and Arca Live posts as an e-book, plus imported TXT files. It is built for e-ink screens. It replaced a Capacitor/Lit app, which is kept in `legacy/` for reference. Do not edit `legacy/`.

## Commands

- Install dependencies: `flutter pub get`
- Offline checks (run these before every commit): `flutter analyze --no-fatal-infos` and `flutter test --exclude-tags live`
- Live tests, which use the real sites: `flutter test --tags live`
- Debug build: `flutter build apk --debug`. Release build: `flutter build apk --release`. Debug and profile builds, and release builds without `android/key.properties`, use the debug key and install as `app.articlereader.debug` (label `ArticleReader (디버그)`). Android refuses to replace the release-signed app with a debug-signed one, so the separate id lets both be installed.
- Chrome preview (UI check only): start the CORS proxy with `dart run tool/cors_proxy.dart`, then `flutter run -d chrome`. The "Chrome Preview" launch config in `.vscode/launch.json` does both. On the web, `Fetcher` and the image widgets send every site request through the proxy on `127.0.0.1:47817` (`webProxied` in `lib/core/net.dart`). The proxy forwards only to allow-listed DC and Arca hosts, adds the user agent and Referer, and reports the URL after redirects in `x-final-url`. Arca Live still gets the Cloudflare challenge, there is no WebView fallback, and imported TXT files last only until reload. `web/index.html` must keep the `flutter_inappwebview` `web_support.js` script tag.
- On Windows, run `flutter` through PowerShell. In Git Bash, `dart run` splits URLs at `&`.

## Layout

- `lib/core/models.dart`: `Item` (recent list entry), `Article`, `Block` types, `ScrapeException`.
- `lib/core/net.dart`: `kUserAgent` and the Chrome preview proxy settings. Pure Dart, so `tool/cors_proxy.dart` can import it.
- `lib/core/fetcher.dart`: the only place that downloads HTML. dio with timeouts, retries and a cookie jar. If a host answers with a Cloudflare challenge, that host is fetched through a hidden WebView for the rest of the session (`_viaWebView`). Cloudflare challenges dio by its TLS fingerprint, so copying `cf_clearance` to dio does not work.
- `lib/core/sites.dart`: `Sources` holds the DC and Arca list and article parsers and link rewriting. `parse*` methods are pure and take HTML text.
- `lib/core/paginator.dart`: splits blocks into fixed pages of whole lines using `TextPainter`.
- `lib/core/store.dart`: all persistence (SharedPreferences plus TXT files in the documents directory). `backup.dart` and `updater.dart` build on it.
- `lib/ui`: screens. `theme.dart` holds the e-ink theme and the helpers that keep animations off.
- `android/app/src/main/kotlin/.../MainActivity.kt`: method channel `articlereader/charset`, used to decode EUC-KR TXT files because Dart has no EUC-KR codec.

## Rules that must not be broken

- No animations anywhere. E-ink ghosts on any motion. Open screens with `pushPlain` and dialogs with `showPlain` (both in `lib/ui/theme.dart`), which are instant. Keep `themeAnimationDuration: Duration.zero`, and never add `AnimatedFoo`, `Hero`, `ListView` scroll physics animations, ink splashes or `Material` colour animations. Every screen's root `Scaffold` uses `key: Eink.themeKey(context)`, because Material widgets cross-fade colour changes for about 200 ms and the key prevents that. `test/ui_test.dart` fails if a frame stays scheduled after a theme change.
- Fonts: KoPubWorld Dotum (interface, links) and Batang (article text), bundled in `assets/fonts` as in the legacy app. Their licence requires shipping `assets/fonts/KoPubWorld-LICENSE.md` with them. Use `Eink.uiFont` and `Eink.readingFont`.
- Reader page: book margins (proportional to the screen), the article title at the top of page 1 only (`Paginator.title`), and the page number shown for 1.5 s after a turn, appearing and disappearing in one frame. Links: unvisited bold with a solid underline, visited regular with a dotted underline. External links are stored in the visited set by raw URL, as in the legacy app.
- DC article text comes from `.write_div` inside `.writing_view_box`, with `.og-div` and `#spoiler_warning` removed.
- The reader draws lines with `_bodyStyle`, and the `Paginator` gets the same style plus `linkStyle`. If the two differ (letter spacing, link face), lines overfill and the last character is clipped.
- Settings: `글자 크기` scales reader lines (30 per screen height at 100%), `화면 배율` zooms the whole interface through `UiScale` in `MaterialApp.builder`. Both range from 80% to 150% in 10% steps and are stored in `ArticleReaderTextScale` and `ArticleReaderUiScale`. Use filled icons.
- Look: Material 3 layout and type scale, drawn flat for e-ink (black, white, one grey `onSurfaceVariant`, outlines instead of shadows or tonal fills). Build UI from the widgets in `lib/ui/theme.dart` (`PlainButton`, `PlainIconButton`, `Segmented`, `TopBar`, `Pager`, `PlainCard`, `DialogTitle`, `DialogActions`), not Material buttons, chips or app bars: their state layers fade.
- The user agent must stay the desktop Chrome string in `kUserAgent` (`lib/core/net.dart`) for dio and for DC pages in the WebView. DCInside serves different markup to mobile user agents and the parsers target the desktop markup. For other hosts the WebView keeps its own user agent: Turnstile compares the UA string with client hints and the JS engine, and a desktop string on Android WebView fails that check. Arca serves the same markup to mobile user agents.
- Network code goes through `Fetcher` only (the updater's GitHub call and `Image.network` are the exceptions; on the web, images use `webProxied`). Do not call dio or `HttpClient` from anywhere else. Do not use `dio_cookie_manager`: DCInside sends `Expires=0`, and that package then fails the whole request. `SafeCookies` ignores bad cookies.
- DC minor galleries live under `/mgallery/` and regular galleries under `/board/`. The `/mgallery/` URL redirects regular galleries and drops `page`. `Sources._dcList` detects this from the final URL and remembers it.
- Storage keys and the backup JSON format match the legacy app (`ArticleReaderRecentBooks`, `ArticleReaderBookmarks`, and so on) so old backups still import. Do not rename them. Page-restore entries carry a `site` field. Legacy entries without it count as DC.
- Parsers drop `script`, `iframe`, `form`, inline handlers and similar. Article text is rendered as Flutter widgets, never as HTML in a WebView.
- Keep user-facing text in Korean.

## Testing notes

- `test/core_test.dart` runs parsers against saved HTML in `test/fixtures/`. If a site changes its markup, refresh the fixtures with curl using the desktop user agent from `kUserAgent`, then fix the parser.
- `test/live_test.dart` is tagged `live` and needs internet. Arca Live answers dio with a Cloudflare 403, so its live test is skipped in `flutter test`, which has no WebView. Check Arca on a real device.
- Do not call `TestWidgetsFlutterBinding.ensureInitialized()` in tests that need real HTTP. It replaces `HttpClient` and answers 400.
- Tests that touch `Store` mock the `plugins.flutter.io/path_provider` channel and call `SharedPreferences.setMockInitialValues`.

## Release

Pushing to `main` with a commit message that starts with `Build` or `Release` runs `.github/workflows/build.yml`. The rest of the first line is the tag, for example `Build v1.0602`. `Release` makes a stable release and `Build` makes a prerelease. The workflow analyzes, tests, signs with the secrets `RELEASE_KEYSTORE` and `RELEASE_KEYSTORE_PASSWORD` (key alias `key0`), builds the APK and attaches it to the GitHub release. The updater picks the release asset ending in `.apk` that does not contain `unsigned`.

Version tags are read as `major.fraction`: `v1.07` is newer than `v1.0602`. See `Updater.compare`.

## Known limits

- Arca Live through plain dio gets a Cloudflare challenge (`test/fixtures/arca_challenge.html` is a real one), so Arca pages load through the WebView on a device. This path has not been run on a real device yet. An interactive Turnstile (checkbox) cannot be solved in the hidden WebView and ends in `CHALLENGE_FAILED` after 30 s.
- `flutter_inappwebview` is pinned to a beta (`6.2.0-beta.3`) because 6.1.5 fails to build with the current Gradle.
