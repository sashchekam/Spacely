# События аналитики Spacely

Каталог задаёт смысл событий для всех версий приложения. Изменения вносятся в [events.json](events.json). Справочник обновляется командой `python3 scripts/analytics-catalog.py`.

Для воронки считайте пользователей. Успешная попытка сжатия имеет `completed_count > 0`. Разница размеров показывает уменьшение копий. Удаление оригиналов учитывается отдельно.

## События

### `tutorial_begin`

Один раз за вход на экран онбординга после сплэша. Листание страниц не создаёт новых событий.

Модуль или метод — `AppFeature`.

### `library_access_resolved`

Онбординг получил ответ на запрос доступа. Чтение разрешений при запуске или возврате из настроек сюда не входит.

Модуль или метод — `OnboardingFeature`.

Обязательные параметры — `library_access`.

### `tutorial_complete`

Онбординг заканчивается после ответа на запрос доступа, в том числе при отказе.

Модуль или метод — `OnboardingFeature`.

### `screen_view`

Первый видимый экран или смена экрана либо категории. Закрытие шторки возвращает просмотр нижележащего экрана. Сплэш и меню отладки пропускаются.

Модуль или метод — `AppFeature`.

Обязательные параметры — `screen_name`, `source`.

Необязательные параметры — `category`.

### `compression_started`

Очередь сохранила новую пачку. file_count включает принятые уникальные файлы после фильтрации. Возобновление и повтор ошибок не создают новый старт.

Модуль или метод — `CompressionQueue.enqueue`.

Обязательные параметры — `file_count`, `preset`, `save_mode`.

### `compression_paused`

Очередь перешла в паузу. При запуске с незавершённой пачкой фиксируется interrupted. Смена причины даёт новое событие.

Модуль или метод — `CompressionQueue`.

Обязательные параметры — `pause_reason`.

### `compression_resumed`

Очередь перешла из паузы в работу автоматически или по кнопке. Передаётся причина завершившейся паузы.

Модуль или метод — `CompressionQueue`.

Обязательные параметры — `pause_reason`.

### `comparison_preview_ready`

Первый готовый предпросмотр за открытие сравнения, включая успех после повтора. Последующие кадры видео пропускаются.

Модуль или метод — `ComparisonFeature`.

Обязательные параметры — `media_kind`.

### `comparison_preview_failed`

Подготовка предпросмотра завершилась ошибкой, в том числе при выборе другого кадра видео. Отмена запроса пропускается.

Модуль или метод — `ComparisonFeature`.

Обязательные параметры — `media_kind`, `error`.

### `compression_finished`

Попытка обработки завершилась, включая отмену или полный сбой. file_count охватывает задания попытки. При повторе учитываются только повторные задания, после перезапуска приложения — задания, которые оставались незавершёнными при загрузке. Завершённая пачка при повторном открытии события не даёт.

Модуль или метод — `CompressionQueue`.

Обязательные параметры — `file_count`, `completed_count`, `failed_count`, `optimal_count`, `cancelled_count`, `bytes_before`, `bytes_after`.

### `originals_deleted`

PhotoKit подтвердил транзакцию удаления. file_count — число существовавших оригиналов в транзакции. Пустой запрос, отмена и ошибка пропускаются.

Модуль или метод — `CompressionQueue.deleteOriginals`.

Обязательные параметры — `file_count`.

### `debug_test`

Один раз за нажатие кнопки тестовой отправки в меню отладки.

Модуль или метод — `DebugMenuFeature`.

Обязательные параметры — `debug_text`, `debug_number`, `debug_decimal`.

## Параметры

| Имя | Тип | Значение |
| --- | --- | --- |
| `file_count` | integer | Количество файлов в операции. |
| `pause_reason` | string | Причина паузы очереди: overheated, background_time_expired или interrupted. |
| `media_kind` | string | Тип файла: photo или video. |
| `error` | string | Тип и вариант ошибки либо домен и код, до 100 символов. |
| `preset` | string | Пресет сжатия или custom для ручных параметров. |
| `save_mode` | string | Режим сохранения copy или replace. |
| `completed_count` | integer | Созданные сжатые копии. |
| `failed_count` | integer | Файлы с ошибкой обработки. |
| `optimal_count` | integer | Файлы, для которых сжатая копия не дала достаточной экономии. |
| `cancelled_count` | integer | Отменённые задания. |
| `bytes_before` | integer | Суммарный размер оригиналов успешно сжатых файлов, байты. |
| `bytes_after` | integer | Суммарный размер сохранённых копий этих файлов, байты. |
| `screen_name` | string | overview, manual_selection, onboarding, browser, comparison, settings, compression_setup или compression_run. |
| `source` | string | in_app, widget, quick_action или deep_link. |
| `category` | string | Категория списка или настроек сжатия, если она известна. |
| `library_access` | string | Системный результат запроса доступа к галерее (LibraryAccess.rawValue). |
| `debug_text` | string | Фиксированная строка Spacely. |
| `debug_number` | integer | Номер тестового события. |
| `debug_decimal` | decimal | Тестовое значение 0.5. |
