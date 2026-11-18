# frozen_string_literal: true

RSpec.describe WebDataCollector::Item do
  subject(:item) do
    described_class.new({ "title" => "Book", price: 10.5 }, scraped_at: Time.utc(2026, 1, 2, 3, 4, 5))
  end

  it "normalizes attribute names to symbols" do
    expect(item.fields).to eq(%i[title price])
  end

  it "gives hash-style and method-style access to attributes" do
    expect(item[:title]).to eq("Book")
    expect(item["price"]).to eq(10.5)
    expect(item.title).to eq("Book")
    expect(item).to respond_to(:price)
  end

  it "allows updating and adding attributes" do
    item.price = 12
    item[:rating] = 5
    expect(item.price).to eq(12)
    expect(item.rating).to eq(5)
  end

  it "raises NoMethodError for unknown attributes" do
    expect { item.unknown_field }.to raise_error(NoMethodError)
  end

  it "rejects non-hash attributes and invalid keys" do
    expect { described_class.new([1, 2]) }.to raise_error(ArgumentError, /must be a Hash/)
    expect { described_class.new(1 => "x") }.to raise_error(ArgumentError, /Symbol or String/)
  end

  it "converts to an export-ready hash with ISO-8601 timestamp" do
    expect(item.to_h).to eq(title: "Book", price: 10.5, scraped_at: "2026-01-02T03:04:05Z")
  end

  it "can be rebuilt from its hash form" do
    copy = described_class.from_h(item.to_h)
    expect(copy).to eq(item)
    expect(copy.scraped_at).to eq(item.scraped_at)
  end

  it "compares by attribute values" do
    expect(described_class.new(title: "Book", price: 10.5)).to eq(item)
    expect(described_class.new(title: "Other")).not_to eq(item)
  end

  it "has a readable inspect for debugging" do
    expect(item.inspect).to eq('#<Item title="Book", price=10.5>')
  end
end
