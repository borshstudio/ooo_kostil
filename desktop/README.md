# УмныйСклад для оператора

Flutter-приложение для Windows. Цель macOS используется для разработки и локальной проверки интерфейса.

## Локальный запуск

Из каталога `desktop/` с установленным Flutter:

```sh
flutter pub get
flutter run -d macos --dart-define=WAREHOUSE_DEMO=true
```

Деморежим использует 24 тестовые ячейки и хранит только счётчик выданных заданий до перезапуска. В нём можно проверить карту, поиск, форму и пример журнала. Полный сценарий с подтверждением на телефоне проводится на общем стенде 1С.

## Подключение к стенду

Передайте базовый URL HTTP-сервиса 1С с префиксом публикации. Подставьте адрес стенда вместо примера:

```sh
flutter run -d macos --dart-define=WAREHOUSE_API_URL=https://warehouse.example/warehouse/hs/wms
```

На Windows запустите `flutter run -d windows` с тем же параметром. Для сборки нужны Flutter и Visual Studio с компонентом Desktop development with C++.

```powershell
flutter build windows --release --dart-define=WAREHOUSE_API_URL=https://warehouse.example/warehouse/hs/wms
```

Передавайте весь каталог `build/windows/x64/runner/Release/` и запускайте из него `smart_warehouse_desktop.exe`. Если сборка выполнена для другой архитектуры, используйте её каталог вместо `x64`.

Адрес стенда можно сменить в PowerShell при запуске той же сборки из каталога `Release`:

```powershell
$env:WAREHOUSE_API_URL = 'https://warehouse.example/warehouse/hs/wms'
$env:WAREHOUSE_DEMO = 'false'
.\smart_warehouse_desktop.exe
```

Карта и журнал обновляются каждые пять секунд, вручную и после создания задания. На общем стенде проверьте остатки `10/0 → 6/4 → 6/1` и три записи в журнале по [контрольному сценарию](../demo/README.md).

## Проверки

```sh
flutter analyze
flutter test
```
