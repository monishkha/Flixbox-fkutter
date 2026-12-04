# FlixBox Flutter App (Android · Android TV · iOS · Tablet · Web · Desktop)

Complete Flutter conversion of **FlixBox** built with **SOLID architecture**, **Provider state management** (minimal `setState`), **1:1 identical OTT UI & app icon**, and a **fast-play `media_kit` (`libmpv`) video player**.

## Quick Start

```bash
cd flutter_app
flutter pub get
```

Run on your target platform:
- **Android Mobile / Tablet / Android TV**: `flutter run -d android`
- **Web**: `flutter run -d chrome`
- **iOS**: `flutter run -d ios`
- **Windows / macOS / Linux**: `flutter run -d windows` (or `macos` / `linux`)

Build release APK (supports both Mobile/Tablet and Android TV Leanback):
```bash
flutter build apk --release
```

*(Optional)* Regenerate launcher icons if you ever replace `assets/icon/flixbox_icon.png`:
```bash
dart run flutter_launcher_icons
```

## Architecture (SOLID + Provider)
- `lib/core/` — Platform definitions, theme tokens, responsive breakpoints (Mobile / Tablet / Desktop / TV), smart mismatch filter.
- `lib/data/` — Models, SWR HTTP client, and Dependency-Inverted repository interfaces (`ICatalogRepository`, `IPlaybackRepository`, `IStorageRepository`) with implementations.
- `lib/presentation/providers/` — `AppProvider`, `HomeProvider`, `OttPlatformProvider`, `DetailProvider`, `SearchProvider`, `LiveTvProvider`, and fast-play `PlayerProvider`.
- `lib/presentation/widgets/` — `TvFocusable` (Touch + Hover + TV D-pad), `OttRail`, `OttBrandMark`, `MovieCard`, `ShelfRow`, `OttShimmer`, `OttSplashOverlay`.
- `lib/presentation/screens/` — `MainShellScreen`, `FlixBoxHomeScreen`, `OttPlatformScreen`, `MovieDetailScreen`, `SearchScreen`, `ExploreAllScreen`, `LiveTvScreen`, and `VideoPlayerScreen`.
