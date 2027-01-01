# Сборка Android APK (Windows)

**Статус:** debug APK собирается и проверяется (см. «Проверено»). Release-подпись/Google Play и запуск на реальном устройстве/эмуляторе — не выполнялись.

## Что уже настроено в репозитории
- `project.godot`:
  - `window/handheld/orientation=0` (landscape);
  - `rendering/textures/vram_compression/import_etc2_astc=true` — обязательно для Android-экспорта;
  - `renderer/rendering_method="gl_compatibility"` (в т.ч. `.mobile`).
- `export_presets.cfg` — пресет **Android**:
  - package: `com.maxnemolist.infinitetower`, название «Infinite Tower», `versionCode=1`, `versionName="0.1.0"`;
  - архитектура: `arm64-v8a` (современные телефоны); при необходимости добавить `armeabi-v7a`/`x86_64` в пресете;
  - `gradle_build/use_gradle_build=false` (сборка на prebuilt-шаблоне `android_debug.apk` / `android_release.apk`, Gradle не нужен), `gradle_build/export_format=0` (APK);
  - `export_filter="all_resources"`, `include_filter="*.json"` (JSON-данные `data/*.json` и `data/rpg/*.json` попадают в APK), `exclude_filter="tests/*,tools/*,docs/*,preview_screenshots/*,*.md"`; `preview_screenshots/` — локальная папка предпросмотра, в репозиторий не входит;
  - иконки: `assets/export/android_icon_192.png` (обычная), `android_icon_fg_432.png` / `android_icon_bg_432.png` (адаптивная), мастер `android_icon_512.png`.
- `.gitignore`: `build/`, `*.apk`, `*.aab` — артефакты сборки не коммитятся.

## Требования к окружению
1. **Godot 4.8-stable** (в проекте используется `Godot_v4.8-stable_win64.exe` в корне; в git не коммитится).
2. **Export templates 4.8.stable** в `%APPDATA%\Godot\export_templates\4.8.stable\`: достаточно `android_debug.apk`, `android_release.apk`, `version.txt`. Берутся из официального `Godot_v4.8-stable_export_templates.tpz` (можно скачать только Android-файлы по HTTP Range, не весь 1.35 ГБ архив).
3. **Android SDK** (на этом ПК: `C:\Users\Макс\AppData\Local\Android\Sdk`):
   - `platform-tools` (adb), `platforms/android-36`, `build-tools/36.1.0` (Godot 4.8 требует именно `build-tools/36.1.0`; `sdkmanager` устанавливает: `cmd /c "...\sdkmanager.bat" "build-tools;36.1.0"` — кавычки нужны, иначе cmd разбивает `;`), `licenses/`.
4. **JDK 17+** (подходит JBR из Android Studio: `C:\Program Files\Android\Android Studio\jbr`, java 25), в нём `keytool`/`jarsigner`.
5. **Debug-keystore** `%USERPROFILE%\.android\debug.keystore` (alias `androiddebugkey`, пароли `android`). Для release нужен собственный keystore (в репозиторий не коммитить!).

## Настройка Godot (Editor Settings)
В `%APPDATA%\Godot\editor_settings-4.8.tres` (или через редактор: Editor Settings → Export → Android):
```
export/android/android_sdk_path = "C:/Users/<user>/AppData/Local/Android/Sdk"
export/android/java_sdk_path = "C:/Program Files/Android/Android Studio/jbr"
export/android/debug_keystore = "C:/Users/<user>/.android/debug.keystore"
export/android/debug_keystore_user = "androiddebugkey"
export/android/debug_keystore_pass = "android"
```
Если в пути пользователя есть кириллица, для SDK/keystore можно указать короткий ASCII-путь (`C:/Users/4D88~1/...`).

## Сборка (PowerShell)
```powershell
$g = 'D:\project\Infinite-Tower'
$godot = Join-Path $g 'Godot_v4.8-stable_win64.exe'
$env:ANDROID_HOME = 'C:\Users\Макс\AppData\Local\Android\Sdk'
$env:ANDROID_SDK_ROOT = $env:ANDROID_HOME
$env:JAVA_HOME = 'C:\Program Files\Android\Android Studio\jbr'
New-Item -ItemType Directory -Force 'D:\AI\logs\apk' | Out-Null
# 1) импорт ресурсов (иконки, ETC2/ASTC)
& $godot --headless --path $g --import
# 2) debug APK (подпись debug-ключом, ставится на телефон при разрешении «неизвестных источников»)
& $godot --headless --path $g --export-debug "Android" 'D:\AI\logs\apk\InfiniteTower-debug.apk'
# 3) release APK (нужен release-keystore в настройках экспорта; без него подпишется debug-ключом)
& $godot --headless --path $g --export-release "Android" 'D:\AI\logs\apk\InfiniteTower-release.apk'
```
Артефакт по умолчанию из пресета: `build/android/InfiniteTower.apk` (локально, не коммитится).

## Проверка APK
```powershell
& "$env:ANDROID_HOME\build-tools\36.0.0\apksigner.bat" verify --verbose --print-certs D:\AI\logs\apk\InfiniteTower-debug.apk
& "$env:ANDROID_HOME\build-tools\36.0.0\aapt.exe" dump badging D:\AI\logs\apk\InfiniteTower-debug.apk
```
Ожидаемое: `Verifies`, package `com.maxnemolist.infinitetower` versionCode 1 versionName 0.1.0, sdkVersion 24, targetSdk 36, `native-code: 'arm64-v8a'`, внутри APK — `assets/data/*.json`, `assets/data/rpg/*.json`, `assets/scripts/**/*.gdc`, `assets/project.binary`, `assets/assets.sparsepck`, `lib/arm64-v8a/libgodot_android.so`.

## Проверено (2026-12-31/2027-01-01, этот ПК)
- Установлены export templates `4.8.stable` (`android_debug.apk` 121.3 МБ, `android_release.apk` 102.9 МБ, `version.txt` = `4.8.stable`) и `build-tools;36.1.0` в Android SDK.
- `--export-debug "Android"` → `InfiniteTower-debug.apk` (29.2 МБ), exit 0.
- `apksigner verify`: подпись v2/v3 валидна, сертификат `CN=Android Debug, O=Android, C=US`.
- `aapt dump badging`: пакет/версия/иконки/arm64 — корректны; в APK присутствуют все JSON-каталоги и скрипты.
- **Не проверялось:** установка и запуск на реальном телефоне/эмуляторе (на момент сборки устройство по adb не подключено), release-подпись пользовательским ключом, сборка AAB для Google Play.

## Установка на телефон
1. Скопировать `InfiniteTower-debug.apk` на телефон (USB/облако/мессенджер).
2. Разрешить установку из неизвестных источников для файлового менеджера/браузера.
3. Открыть APK → «Установить» → запустить «Infinite Tower» (landscape).
Debug-сборка помечена как отладочная (DEBUG) и подписана debug-ключом — для личного тестирования этого достаточно.
