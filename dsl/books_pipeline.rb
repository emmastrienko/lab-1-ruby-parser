# frozen_string_literal: true

# Конвеєр збору даних з каталогу Books to Scrape (https://books.toscrape.com) —
# навчального сайту, створеного спеціально для практики веб-скрейпінгу.
#
# Запуск:  ruby main.rb --pipeline dsl/books_pipeline.rb
#     або:  bundle exec rake "pipeline[dsl/books_pipeline.rb]"

pipeline "Books to Scrape: Mystery" do
  source "https://books.toscrape.com/catalogue/category/books/mystery_3/index.html", timeout: 15
  items "article.product_pod"
  next_page "li.next a"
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

  # Фільтри застосовуються по черзі (логічне І); далі йдуть лише записи, що пройшли всі.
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
