# web_data_collector

Ruby-застосунок для автоматизованого збору, обробки, збереження та експорту вебданих
з власною DSL для декларативного опису конвеєра обробки.

Лабораторна робота №1 з дисципліни «Мережеві інформаційні технології».

- **Частина I** — парсер, моделі `Item` / `ItemCollection`, SQLite, YAML-конфігурація, логування, `Engine`.
- **Частина II** — DSL `pipeline ... do ... end` та виконавець `PipelineRunner`, який використовує компоненти Частини I.
- **Додаткові розширення** — експорт у JSON / CSV / YAML, окремий компонент `Configurator`,
  `Enumerable` у колекції, багатопотокове завантаження зображень.

## Джерело даних

[Books to Scrape](https://books.toscrape.com) — публічний «пісочний» каталог книжок, створений
спеціально для навчання веб-скрейпінгу (збір даних з нього дозволений). Персональних даних він не містить.
Застосунок також за замовчуванням дотримується `robots.txt`, робить паузу між запитами (`delay`)
і представляється власним `User-Agent`.

Поля, що збираються:

| Поле           | CSS-селектор (відносно `article.product_pod`) | Як отримується                     | Приклад |
|----------------|-----------------------------------------------|------------------------------------|---------|
| `title`        | `h3 a`                                        | атрибут `title` (повна назва)      | `A Light in the Attic` |
| `url`          | `h3 a`                                        | атрибут `href` → абсолютна адреса  | `https://books.toscrape.com/catalogue/a-light-in-the-attic_1000/index.html` |
| `price`        | `.price_color`                                | текст → число (`price`)            | `51.77` |
| `rating`       | `p.star-rating`                               | атрибут `class` → число (`star_rating`) | `3` |
| `availability` | `.availability`                               | текст, зайві пробіли прибрано      | `In stock` |
| `image_url`    | `.image_container img`                        | атрибут `src` → абсолютна адреса   | `https://books.toscrape.com/media/cache/...jpg` |
| `category`     | `.page-header h1` (рівень сторінки)           | текст                              | `All products` |

Пагінація — посилання `li.next a`. Ключ унікальності — `url`.

## Вимоги до середовища

- Ruby **3.1+** (перевірено на 3.4), Bundler
- Windows: [RubyInstaller](https://rubyinstaller.org/) **with Devkit** (потрібен для деяких нативних гемів)
- Доступ до інтернету для реального запуску (тести працюють офлайн)

## Встановлення

```bash
ruby -v && bundle -v
bundle install
```

## Структура проєкту

```
├── main.rb                     # точка входу (CLI)
├── Rakefile                    # rake run / pipeline / spec / db:show / db:reset / clean
├── config/settings.yml         # конфігурація
├── dsl/books_pipeline.rb       # приклад DSL-конвеєра
├── lib/
│   ├── web_data_collector.rb   # підключення всіх компонентів
│   ├── item.rb                 # модель запису
│   ├── item_collection.rb      # колекція (Enumerable): пошук, фільтрація, сортування, експорт
│   ├── field_definition.rb     # опис поля: селектор, атрибут, перетворення, обов'язковість
│   ├── transforms.rb           # іменовані нормалізатори (price, star_rating, absolute_url, ...)
│   ├── filter.rb               # умови відбору записів
│   ├── item_processor.rb       # дедуплікація → фільтри → сортування → ліміт
│   ├── http_fetcher.rb         # Mechanize: таймаути, повтори, robots.txt
│   ├── simple_website_parser.rb# парсинг сторінок і пагінація
│   ├── database_connector.rb   # SQLite: таблиця, upsert без дублікатів, читання
│   ├── exporters/              # JSON, CSV, YAML
│   ├── configurator.rb         # завантаження та перевірка YAML-конфігурації
│   ├── app_logger.rb           # журнал у файл + консоль
│   ├── image_downloader.rb     # багатопотокове завантаження зображень
│   ├── engine.rb               # координація основного процесу (Частина I)
│   └── dsl/                    # Частина II: Pipeline, PipelineBuilder, PipelineRunner
├── spec/                       # RSpec-тести та HTML-фікстури
├── data/  output/  logs/       # створюються автоматично, у git не потрапляють
```

## Конфігурація

Файл `config/settings.yml` (ключові параметри):

| Секція        | Параметр | Опис |
|---------------|----------|------|
| `application` | `log_level`, `log_file`, `log_to_stdout` | рівень і місце журналу |
| `source`      | `url`, `timeout`, `retries`, `max_pages`, `delay`, `respect_robots`, `user_agent` | джерело та мережеві параметри |
| `parser`      | `item_selector`, `next_page_selector`, `fields[]` | селектори; поле: `name`, `selector`, `attribute`, `transform`, `required`, `default`, `multiple`, `scope` |
| `processing`  | `unique_by`, `filters[]`, `sort_by`, `sort_order`, `limit` | обробка; фільтр: `{ field, op, value }` |
| `database`    | `path`, `table`, `unique_by` | SQLite |
| `output`      | `directory`, `file_name`, `formats` (або `format`) | експорт: `json`, `csv`, `yaml` |
| `images`      | `enabled`, `field`, `directory`, `threads` | завантаження зображень |

Оператори фільтрів: `eq`, `neq`, `gt`, `gte`, `lt`, `lte`, `contains`, `matches`, `in`, `present`.
Перетворення: `strip`, `squish`, `downcase`, `upcase`, `integer`, `float`, `price`, `star_rating`, `absolute_url`, `presence`.

Перевірка під час завантаження: наявність обов'язкових параметрів, коректність URL, CSS-селекторів,
чисел, рівня журналу, форматів, операторів фільтрів і назв перетворень. Усі знайдені проблеми
виводяться одним списком.

**Перевизначення без редагування файлу** (пріоритет за зростанням):
`config/settings.yml` → `config/settings.local.yml` (ігнорується git, місце для локальних/чутливих значень) →
змінні середовища `WDC_SOURCE_URL`, `WDC_MAX_PAGES`, `WDC_DATABASE_PATH`, `WDC_LOG_LEVEL`.

## Запуск

```bash
ruby main.rb                               # збір за config/settings.yml
ruby main.rb --format json,csv,yaml        # інші формати експорту
ruby main.rb --show 10                     # показати записи з SQLite
ruby main.rb --pipeline dsl/books_pipeline.rb   # запуск DSL-конвеєра
ruby main.rb --help
```

Або через Rake: `bundle exec rake run`, `bundle exec rake "pipeline[dsl/books_pipeline.rb]"`,
`bundle exec rake "db:show[20]"`, `bundle exec rake db:reset`, `bundle exec rake clean`.

Коди завершення: `0` — успіх, `1` — помилка виконання (мережа, парсинг, БД, експорт),
`2` — помилка конфігурації / DSL.

### Приклад результату

```
2026-11-18 14:02:11 INFO  === web_data_collector started ===
2026-11-18 14:02:11 INFO  Source URL: https://books.toscrape.com/catalogue/page-1.html
2026-11-18 14:02:11 INFO  Fetching page 1: https://books.toscrape.com/catalogue/page-1.html
2026-11-18 14:02:12 INFO  Page 1: 20 item(s) extracted
...
2026-11-18 14:02:14 INFO  SQLite items: 60 inserted, 0 updated, 0 skipped
2026-11-18 14:02:14 INFO  Exported 60 item(s) to .../output/items.json (JSON)

Run summary
  Source:           https://books.toscrape.com/catalogue/page-1.html
  Pages fetched:    3
  Items extracted:  60 (invalid elements skipped: 0)
  After processing: 60 (duplicates: 0, filtered out: 0)
  SQLite:           60 new, 0 updated, 0 skipped (table 'items' now has 60 rows)
  Exported to:      .../output/items.json, .../output/items.csv
```

Повторний запуск дає `0 new, 60 updated` — дублікати не створюються.

## Архітектура (Частина I)

```
main.rb ─► Engine ─► Configurator (YAML + перевірка)
                 ├─► SimpleWebsiteParser ─► HttpFetcher (Mechanize) ─► Nokogiri
                 │        └─ FieldDefinition + Transforms ─► Item ─► ItemCollection
                 ├─► ItemProcessor (дедуплікація, Filter, сортування, ліміт)
                 ├─► ImageDownloader (опційно, потоки)
                 ├─► DatabaseConnector (SQLite)
                 └─► Exporters (JSON / CSV / YAML)
```

- **Item** — запис із динамічним набором атрибутів (визначається конфігурацією), доступ `item[:price]` / `item.price`, `to_h`, `inspect`, порівняння.
- **ItemCollection** — `include Enumerable`; `add`/`<<` з перевіркою типу, `size`, `each`, `where`, `find_by`, `select`/`reject`, `sort_by_field` (nil в кінці), `uniq_by`, `to_hashes`, `to_json`.
- **SimpleWebsiteParser** — завантажує сторінки, знаходить елементи, будує `Item`, йде за пагінацією.
  Якщо перша сторінка недоступна чи не містить елементів — зрозуміла помилка (`NetworkError`/`ParseError`);
  якщо збій на наступній сторінці — попередження і частковий результат; елемент без обов'язкового поля пропускається.
- **DatabaseConnector** — таблиця з колонкою-ключем `UNIQUE`, колонки для нових полів додаються автоматично;
  повторний запуск оновлює наявні рядки (`UPDATE`) замість вставки копій. Значення передаються лише
  параметрами `?`; імена таблиць/колонок перевіряються регулярним виразом.
- **Помилки** — ієрархія `WebDataCollector::Error`: `ConfigurationError`, `NetworkError` (таймаути, DNS, HTTP-коди,
  robots.txt; повтори з експоненційною затримкою для 5xx/429/таймаутів), `ParseError`, `StorageError`, `ExportError`.
  Користувач бачить коротке повідомлення, подробиці — у `logs/app.log`.

## DSL (Частина II)

```ruby
pipeline "Books to Scrape: Mystery" do
  source "https://books.toscrape.com/catalogue/category/books/mystery_3/index.html", timeout: 15
  items "article.product_pod"     # селектор одного запису
  next_page "li.next a"           # пагінація
  pages 2
  delay 0.5

  extract do
    field :title,    selector: "h3 a", attribute: "title", required: true
    field :url,      selector: "h3 a", attribute: "href", transform: :absolute_url, required: true
    field :price,    selector: ".price_color", transform: :price
    field :rating,   selector: "p.star-rating", attribute: "class", transform: :star_rating
    field :category, selector: ".page-header h1", scope: :page, transform: :squish
    field :in_stock, selector: ".availability" do |text|
      text.include?("In stock")
    end
  end

  filter :price do |value|
    value.to_f > 0
  end
  filter :rating, gte: 3
  reject :title, matches: "^\\s*$"
  sort_by :price, :desc

  save_to :sqlite, path: "data/items.sqlite3", table: "mystery_books", unique_by: :url
  export :json, path: "output/mystery_books.json"
  export :csv,  path: "output/mystery_books.csv"
end
```

| Конструкція | Призначення |
|---|---|
| `pipeline "Назва" do ... end` | опис конвеєра; результат — об'єкт `Pipeline` |
| `source url, timeout:, retries:, user_agent:, respect_robots:` | джерело (URL перевіряється перед запуском) |
| `items`, `next_page`, `pages`, `delay` | селектор запису, пагінація, кількість сторінок, пауза |
| `extract { field :name, selector:, attribute:, transform:, required:, default:, multiple:, scope: }` | поля; блок у `field` — власне перетворення |
| `filter :field do \|value\| ... end` | залишити записи, де блок для значення поля повертає істину |
| `filter do \|item\| ... end` | умова на весь запис |
| `filter :field, op: value` | скорочена форма (`gt`, `gte`, `lt`, `lte`, `eq`, `neq`, `contains`, `matches`, `in`, `present`) |
| `reject ...` | те саме, але відкидає записи, що відповідають умові |
| `sort_by :field, :asc/:desc`, `limit n`, `unique_by :field` | сортування, обмеження, ключ дедуплікації |
| `save_to :sqlite, path:, table:, unique_by:` | збереження через `DatabaseConnector` з Частини I |
| `export :json/:csv/:yaml, path:` | експорт через `Exporters` з Частини I (можна кілька) |
| `download_images field:, to:, threads:` | багатопотокове завантаження зображень |

**Як працює фільтрація.** Після парсингу записи де-дублюються за ключем (`unique_by` або ключ `save_to`),
потім фільтри застосовуються послідовно в порядку оголошення (логічне «І»): до кожного наступного фільтра
і до етапів збереження/експорту потрапляють лише записи, що пройшли всі попередні. Польовий фільтр отримує
значення поля, записний — сам `Item`. Якщо блок фільтра кидає виняток, запис відкидається, а в журнал
пишеться попередження. Значення `nil` у порівняннях (`gt`, `lt` …) вважається таким, що не проходить умову.

**Архітектура:** `PipelineBuilder` / `FieldsBuilder` приймають виклики DSL → `Pipeline` зберігає конфігурацію
→ `PipelineRunner` перевіряє її і виконує етапи `parse → filter → [images] → save → export`, використовуючи
`SimpleWebsiteParser`, `ItemProcessor`, `DatabaseConnector`, `Exporters`. Помилка етапу повертається як
`StageError` з назвою етапу.

**Валідація перед запуском:** відсутній/некоректний URL, відсутній селектор записів, жодного поля, некоректний
CSS-селектор чи параметр поля, дублікати полів, фільтр/сортування за невідомим полем, непідтримуване сховище
або формат експорту, некоректний шлях до файлу, відсутність і `save_to`, і `export`. Невідоме ключове слово
(наприклад, друкарська помилка `sourse`) одразу дає зрозумілу помилку.

**Безпека:** `eval` для рядків не використовується. DSL-файл — звичайний Ruby-файл, що підключається через
`Kernel#load` (як `Rakefile`/`Gemfile`); блоки виконуються через `instance_eval(&block)` на об'єктах-будівниках,
які мають лише явні методи DSL. Як і будь-яку Ruby-конфігурацію, завантажуйте лише DSL-файли, яким довіряєте.

## Тести

```bash
bundle exec rspec          # або: bundle exec rake
```

Тести працюють офлайн: замість мережі використовується `FakeFetcher` з HTML-фікстурами
(`spec/fixtures`), що повторюють розмітку books.toscrape.com, а SQLite і файли експорту створюються
у тимчасових каталогах. Покрито: `Item`, `ItemCollection`, поля та перетворення, фільтри й обробку,
парсер (пагінація, обов'язкові поля, зміна структури сторінки, мережеві помилки, частковий результат),
SQLite (створення, читання, відсутність дублікатів, оновлення, SQL-ін'єкції, помилки), експорт (JSON/CSV/YAML,
некоректні шляхи), конфігурацію (значення за замовчуванням, перевизначення, помилки), `Engine` наскрізно,
DSL (побудова конфігурації, помилки синтаксису DSL, валідація, завантаження файлу) і `PipelineRunner`
(повний цикл, повторний запуск, помилки етапів).
