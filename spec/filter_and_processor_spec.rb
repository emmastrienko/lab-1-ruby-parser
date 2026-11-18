# frozen_string_literal: true

RSpec.describe WebDataCollector::Filter do
  let(:item) { WebDataCollector::Item.new(title: "Sharp Objects", price: 47.82, rating: 4, tags: %w[crime]) }

  it "checks a field with a block" do
    expect(described_class.new(field: :price) { |v| v > 40 }.call(item)).to be(true)
    expect(described_class.new(field: :price) { |v| v > 50 }.call(item)).to be(false)
  end

  it "checks a whole record with a block" do
    expect(described_class.new { |i| i.rating >= 4 && i.price < 50 }.call(item)).to be(true)
  end

  it "supports operator conditions" do
    expect(described_class.condition(:price, :gt, 40).call(item)).to be(true)
    expect(described_class.condition(:price, :lte, "£40").call(item)).to be(false)
    expect(described_class.condition(:title, :contains, "sharp").call(item)).to be(true)
    expect(described_class.condition(:title, :matches, "^Sharp").call(item)).to be(true)
    expect(described_class.condition(:rating, :in, [4, 5]).call(item)).to be(true)
    expect(described_class.condition(:tags, :contains, "crime").call(item)).to be(true)
    expect(described_class.condition(:missing, :present).call(item)).to be(false)
  end

  it "treats nil as not comparable" do
    expect(described_class.condition(:missing, :gt, 0).call(item)).to be(false)
  end

  it "can be negated" do
    expect(described_class.condition(:price, :gt, 40).negated.call(item)).to be(false)
  end

  it "builds from YAML and rejects unknown operators" do
    expect(described_class.from_h("field" => "rating", "op" => "gte", "value" => 4).call(item)).to be(true)
    expect { described_class.from_h("field" => "rating", "op" => "approx") }
      .to raise_error(WebDataCollector::ConfigurationError, /unknown filter operator/)
    expect { described_class.from_h("op" => "gt") }.to raise_error(WebDataCollector::ConfigurationError, /no 'field'/)
  end
end

RSpec.describe WebDataCollector::ItemProcessor do
  let(:items) do
    WebDataCollector::ItemCollection.new([
      WebDataCollector::Item.new(url: "a", price: 10.0),
      WebDataCollector::Item.new(url: "b", price: 0.0),
      WebDataCollector::Item.new(url: "a", price: 10.0),
      WebDataCollector::Item.new(url: "c", price: 30.0),
      WebDataCollector::Item.new(url: "d", price: 20.0)
    ])
  end

  it "de-duplicates, filters, sorts and limits" do
    result = described_class.new(unique_by: :url, filters: [WebDataCollector::Filter.condition(:price, :gt, 0)],
                                 sort_by: :price, sort_order: :desc, limit: 2).call(items)
    expect(result.collection.pluck(:url)).to eq(%w[c d])
    expect(result.duplicates_removed).to eq(1)
    expect(result.filtered_out).to eq(1)
    expect(result.limited_out).to eq(1)
  end

  it "excludes items for which a filter raises, and logs a warning" do
    io = StringIO.new
    broken = WebDataCollector::Filter.new(field: :price) { |v| raise "boom" if v == 20.0; true }
    result = described_class.new(filters: [broken], logger: string_logger(io)).call(items)
    expect(result.collection.pluck(:url)).not_to include("d")
    expect(io.string).to include("WARN", "boom")
  end
end
