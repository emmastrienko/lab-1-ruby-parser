# frozen_string_literal: true

RSpec.describe WebDataCollector::DatabaseConnector do
  let(:item_class) { WebDataCollector::Item }
  let(:items) do
    WebDataCollector::ItemCollection.new([
      item_class.new(title: "A", url: "https://x/a", price: 1.5, in_stock: true),
      item_class.new(title: "B", url: "https://x/b", price: 2.0, in_stock: false)
    ])
  end

  around { |example| with_tmpdir { |dir| @dir = dir; example.run } }

  def open_db(&block)
    described_class.open(path: File.join(@dir, "data", "test.sqlite3"), table: "books", &block)
  end

  it "creates the database file, the table and saves items" do
    open_db do |db|
      expect(db.save(items)).to eq(inserted: 2, updated: 0, skipped: 0)
      expect(db.count).to eq(2)
      expect(db.columns).to include("id", "url", "title", "price", "in_stock", "created_at")
    end
    expect(File).to exist(File.join(@dir, "data", "test.sqlite3"))
  end

  it "reads items back with their types" do
    open_db { |db| db.save(items) }
    open_db do |db|
      read = db.all
      expect(read.map(&:title)).to eq(%w[A B])
      expect(read.first.price).to eq(1.5)
      expect(read.first.in_stock).to eq(1)
      expect(read.first.scraped_at).to be_a(Time)
      expect(db.all(limit: 1).size).to eq(1)
      expect(db.find("https://x/b").title).to eq("B")
    end
  end

  it "does not create duplicates on repeated runs; updates existing rows instead" do
    open_db { |db| db.save(items) }
    changed = WebDataCollector::ItemCollection.new([item_class.new(title: "A", url: "https://x/a", price: 9.9)])
    open_db do |db|
      expect(db.save(items)).to eq(inserted: 0, updated: 2, skipped: 0)
      expect(db.save(changed)).to eq(inserted: 0, updated: 1, skipped: 0)
      expect(db.count).to eq(2)
      expect(db.find("https://x/a").price).to eq(9.9)
      expect(db.find("https://x/a").in_stock).to eq(1) # columns absent in the new item are kept
    end
  end

  it "skips items without the unique key" do
    open_db do |db|
      result = db.save([item_class.new(title: "No URL")])
      expect(result).to eq(inserted: 0, updated: 0, skipped: 1)
    end
  end

  it "stores hostile strings safely thanks to parameterized queries" do
    nasty = %(O'Reilly"; DROP TABLE books; --)
    open_db do |db|
      db.save([item_class.new(title: nasty, url: "https://x/'quoted'")])
      expect(db.find("https://x/'quoted'").title).to eq(nasty)
      expect(db.count).to eq(1)
    end
  end

  it "adds columns when new fields appear" do
    open_db do |db|
      db.save(items)
      db.save([item_class.new(url: "https://x/c", isbn: "123")])
      expect(db.columns).to include("isbn")
      expect(db.find("https://x/c").isbn).to eq("123")
    end
  end

  it "stores arrays as JSON" do
    open_db do |db|
      db.save([item_class.new(url: "https://x/t", tags: %w[a b])])
      expect(db.find("https://x/t").tags).to eq(%w[a b])
    end
  end

  it "rejects unsafe identifiers" do
    expect { described_class.new(path: "x.sqlite3", table: "books; DROP TABLE x") }
      .to raise_error(WebDataCollector::ConfigurationError, /table name/)
    expect { described_class.new(path: "x.sqlite3", unique_by: "id") }
      .to raise_error(WebDataCollector::ConfigurationError, /unique key/)
  end

  it "raises StorageError when the database cannot be opened" do
    blocker = File.join(@dir, "file.txt")
    File.write(blocker, "not a directory")
    expect { described_class.open(path: File.join(blocker, "db.sqlite3")) }
      .to raise_error(WebDataCollector::StorageError, /cannot open SQLite database/)
  end

  it "raises StorageError when used without connecting" do
    expect { described_class.new(path: File.join(@dir, "x.sqlite3")).count }
      .to raise_error(WebDataCollector::StorageError, /not connected/)
  end
end
