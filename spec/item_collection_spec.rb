# frozen_string_literal: true

RSpec.describe WebDataCollector::ItemCollection do
  let(:item_class) { WebDataCollector::Item }
  let(:items) do
    [
      item_class.new(title: "B", price: 20.0, rating: 3),
      item_class.new(title: "A", price: 5.0, rating: 5),
      item_class.new(title: "C", price: nil, rating: 1)
    ]
  end

  subject(:collection) { described_class.new(items) }

  it "adds items and reports size" do
    expect(collection.size).to eq(3)
    collection << item_class.new(title: "D")
    expect(collection.size).to eq(4)
  end

  it "accepts only Item objects" do
    expect { collection << { title: "x" } }.to raise_error(ArgumentError, /only .*Item/)
  end

  it "handles an empty collection" do
    empty = described_class.new
    expect(empty).to be_empty
    expect(empty.where(price: 1..2)).to be_empty
    expect(empty.sort_by_field(:price).to_a).to eq([])
    expect(empty.to_hashes).to eq([])
    expect(empty.fields).to eq([])
  end

  it "is Enumerable" do
    expect(collection.map(&:title)).to eq(%w[B A C])
    expect(collection.max_by(&:rating).title).to eq("A")
    expect(collection.each).to be_a(Enumerator)
  end

  it "finds items with conditions (values, ranges, regexps)" do
    expect(collection.where(rating: 3..5).map(&:title)).to eq(%w[B A])
    expect(collection.where(title: /a/i).map(&:title)).to eq(%w[A])
    expect(collection.find_by(title: "A").price).to eq(5.0)
    expect(collection.find_by(title: "Z")).to be_nil
  end

  it "returns ItemCollection from select/reject" do
    expect(collection.select { |i| i.rating > 2 }).to be_a(described_class)
    expect(collection.reject { |i| i.rating > 2 }.map(&:title)).to eq(%w[C])
  end

  it "sorts by a field with nils last" do
    expect(collection.sort_by_field(:price).map(&:title)).to eq(%w[A B C])
    expect(collection.sort_by_field(:price, :desc).map(&:title)).to eq(%w[B A C])
    expect { collection.sort_by_field(:price, :sideways) }.to raise_error(ArgumentError)
  end

  it "removes duplicates by a field" do
    collection << item_class.new(title: "A", price: 99.0)
    expect(collection.uniq_by(:title).map(&:price)).to eq([20.0, 5.0, nil])
  end

  it "removes items" do
    expect(collection.remove(items.first)).to be(true)
    expect(collection.map(&:title)).to eq(%w[A C])
  end

  it "converts to an export-friendly structure" do
    hashes = collection.to_hashes
    expect(hashes.first).to include(title: "B", price: 20.0, rating: 3)
    expect(JSON.parse(collection.to_json).size).to eq(3)
    expect(collection.fields).to eq(%i[title price rating])
  end
end
