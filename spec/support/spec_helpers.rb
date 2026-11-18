# frozen_string_literal: true

# In-memory replacement for HttpFetcher: maps URL -> HTML (or an exception to raise).
# Tests never touch the network.
class FakeFetcher
  attr_reader :requests

  def initialize(pages = {})
    @pages = pages
    @requests = []
  end

  def fetch(url)
    @requests << url
    body = @pages.fetch(url) { raise WebDataCollector::NetworkError, "HTTP 404 received from #{url}" }
    raise body if body.is_a?(Exception)

    WebDataCollector::Response.new(body, url, "UTF-8")
  end
end

module SpecHelpers
  BASE_URL = "https://books.toscrape.com/catalogue/"
  PAGE1_URL = "#{BASE_URL}page-1.html".freeze
  PAGE2_URL = "#{BASE_URL}page-2.html".freeze
  MYSTERY_URL = "https://books.toscrape.com/catalogue/category/books/mystery_3/index.html"
  MYSTERY_PAGE2_URL = "https://books.toscrape.com/catalogue/category/books/mystery_3/page-2.html"

  def fixture(name) = File.read(File.join(__dir__, "..", "fixtures", name), encoding: "UTF-8")

  def books_fetcher
    FakeFetcher.new(PAGE1_URL => fixture("books_page1.html"), PAGE2_URL => fixture("books_page2.html"))
  end

  def book_fields
    [
      WebDataCollector::FieldDefinition.new(name: :title, selector: "h3 a", attribute: "title", required: true),
      WebDataCollector::FieldDefinition.new(name: :url, selector: "h3 a", attribute: "href",
                                            transform: :absolute_url, required: true),
      WebDataCollector::FieldDefinition.new(name: :price, selector: ".price_color", transform: :price),
      WebDataCollector::FieldDefinition.new(name: :rating, selector: "p.star-rating", attribute: "class",
                                            transform: :star_rating),
      WebDataCollector::FieldDefinition.new(name: :availability, selector: ".availability", transform: :squish),
      WebDataCollector::FieldDefinition.new(name: :category, selector: ".page-header h1", scope: :page)
    ]
  end

  def null_logger = Logger.new(nil)

  def string_logger(io) = Logger.new(io).tap { |l| l.formatter = ->(sev, _t, _p, msg) { "#{sev} #{msg}\n" } }

  def with_tmpdir
    Dir.mktmpdir("wdc-spec") { |dir| yield dir }
  end
end
