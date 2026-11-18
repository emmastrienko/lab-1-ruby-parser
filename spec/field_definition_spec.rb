# frozen_string_literal: true

RSpec.describe WebDataCollector::FieldDefinition do
  let(:html) do
    Nokogiri::HTML(<<~HTML)
      <article>
        <h3><a href="book_1/index.html" title="Full Title">Full Ti...</a></h3>
        <p class="price">  £1,234.50 </p>
        <p class="star-rating Four"></p>
        <span class="tag">ruby</span><span class="tag">web</span>
      </article>
    HTML
  end
  let(:context) { { page_url: "https://example.com/catalogue/page-1.html" } }

  def extract(**options, &block)
    described_class.new(**options, &block).extract(html, context)
  end

  it "reads text content by default (stripped)" do
    expect(extract(name: :raw_price, selector: ".price")).to eq("£1,234.50")
  end

  it "reads an HTML attribute" do
    expect(extract(name: :title, selector: "h3 a", attribute: "title")).to eq("Full Title")
  end

  it "applies built-in transforms" do
    expect(extract(name: :price, selector: ".price", transform: :price)).to eq(1234.5)
    expect(extract(name: :rating, selector: ".star-rating", attribute: "class", transform: :star_rating)).to eq(4)
    expect(extract(name: :url, selector: "h3 a", attribute: "href", transform: :absolute_url))
      .to eq("https://example.com/catalogue/book_1/index.html")
  end

  it "applies a list of transforms and then a block, in order" do
    value = extract(name: :t, selector: "h3 a", attribute: "title", transform: %i[upcase]) { |v| "#{v}!" }
    expect(value).to eq("FULL TITLE!")
  end

  it "collects all matches with multiple: true" do
    expect(extract(name: :tags, selector: ".tag", multiple: true)).to eq(%w[ruby web])
  end

  it "returns default (or nil) when nothing matches" do
    expect(extract(name: :x, selector: ".missing")).to be_nil
    expect(extract(name: :x, selector: ".missing", default: "n/a")).to eq("n/a")
  end

  describe "#problems" do
    it "is empty for a valid field" do
      expect(described_class.new(name: :title, selector: "h3 a").problems).to be_empty
    end

    it "reports an invalid name, selector, scope and transform" do
      problems = described_class.new(name: "bad name", selector: "h3[", scope: :everywhere,
                                     transform: :unknown).problems
      expect(problems.join("\n")).to include("identifier", "invalid CSS selector", "scope", "unknown transform")
    end

    it "reports an empty selector" do
      expect(described_class.new(name: :title, selector: " ").problems.first).to match(/non-empty/)
    end
  end

  it "builds from a YAML hash and rejects unknown options" do
    field = described_class.from_h("name" => "price", "selector" => ".p", "transform" => "price")
    expect(field.name).to eq(:price)
    expect(field.transforms).to eq(["price"])
    expect { described_class.from_h("name" => "x", "selector" => ".x", "colour" => "red") }
      .to raise_error(WebDataCollector::ConfigurationError, /unknown option/)
  end
end

RSpec.describe WebDataCollector::Transforms do
  it "parses prices" do
    expect(described_class.apply(:price, "£51.77")).to eq(51.77)
    expect(described_class.apply(:price, "1,234.50 UAH")).to eq(1234.5)
    expect(described_class.apply(:price, "n/a")).to be_nil
  end

  it "parses star ratings" do
    expect(described_class.apply(:star_rating, "star-rating Three")).to eq(3)
    expect(described_class.apply(:star_rating, "5 stars")).to eq(5)
  end

  it "squishes whitespace" do
    expect(described_class.apply(:squish, "  In \n   stock ")).to eq("In stock")
  end

  it "raises on unknown transforms" do
    expect { described_class.apply(:nope, "x") }.to raise_error(ArgumentError, /unknown transform/)
  end
end
