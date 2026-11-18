# frozen_string_literal: true

RSpec.describe WebDataCollector::SimpleWebsiteParser do
  def build(fetcher: books_fetcher, **options)
    described_class.new(url: SpecHelpers::PAGE1_URL, item_selector: "article.product_pod",
                        next_page_selector: "li.next a", fields: book_fields, max_pages: 5,
                        fetcher: fetcher, logger: null_logger, **options)
  end

  it "follows pagination and returns an ItemCollection of Items" do
    fetcher = books_fetcher
    result = build(fetcher: fetcher).parse

    expect(result).to be_a(WebDataCollector::ItemCollection)
    expect(result.size).to eq(6)
    expect(fetcher.requests).to eq([SpecHelpers::PAGE1_URL, SpecHelpers::PAGE2_URL])
  end

  it "extracts and normalizes fields" do
    first = build.parse.first
    expect(first.to_h).to include(
      title: "A Light in the Attic",
      url: "https://books.toscrape.com/catalogue/a-light-in-the-attic_1000/index.html",
      price: 51.77,
      rating: 3,
      availability: "In stock",
      category: "All products"
    )
  end

  it "respects max_pages" do
    fetcher = books_fetcher
    expect(build(fetcher: fetcher, max_pages: 1).parse.size).to eq(3)
    expect(fetcher.requests.size).to eq(1)
  end

  it "records statistics" do
    parser = build
    parser.parse
    expect(parser.stats).to include(pages: 2, items: 6, skipped: 0)
  end

  it "skips elements without required fields" do
    html = <<~HTML
      <article class="product_pod"><h3><a href="x.html" title="Good">Good</a></h3><p class="price_color">£1.00</p></article>
      <article class="product_pod"><p class="price_color">£2.00</p></article>
    HTML
    parser = build
    items = parser.parse_html(html)
    expect(items.map(&:title)).to eq(["Good"])
    expect(parser.stats[:skipped]).to eq(1)
  end

  it "raises ParseError when the page structure changed (no items)" do
    fetcher = FakeFetcher.new(SpecHelpers::PAGE1_URL => "<html><body><p>Redesigned!</p></body></html>")
    expect { build(fetcher: fetcher).parse }
      .to raise_error(WebDataCollector::ParseError, /no elements match item selector/)
  end

  it "raises ParseError on an empty response" do
    fetcher = FakeFetcher.new(SpecHelpers::PAGE1_URL => "  ")
    expect { build(fetcher: fetcher).parse }.to raise_error(WebDataCollector::ParseError, /empty response/)
  end

  it "raises NetworkError when the first page cannot be fetched" do
    expect { build(fetcher: FakeFetcher.new).parse }.to raise_error(WebDataCollector::NetworkError, /404/)
  end

  it "keeps partial results when a later page fails" do
    fetcher = FakeFetcher.new(SpecHelpers::PAGE1_URL => fixture("books_page1.html"),
                              SpecHelpers::PAGE2_URL => WebDataCollector::NetworkError.new("timeout"))
    parser = build(fetcher: fetcher)
    expect(parser.parse.size).to eq(3)
    expect(parser.stats[:errors]).to eq(["timeout"])
  end

  it "validates its configuration" do
    expect { build(url: "ftp://nope") }.to raise_error(WebDataCollector::ConfigurationError, /not a valid http/)
    expect { build(fields: []) }.to raise_error(WebDataCollector::ConfigurationError, /at least one field/)
    expect { build(item_selector: "div[") }.to raise_error(WebDataCollector::ConfigurationError, /item selector/)
  end
end
