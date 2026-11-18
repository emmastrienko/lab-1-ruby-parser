# frozen_string_literal: true

RSpec.describe WebDataCollector::Engine do
  around { |example| with_tmpdir { |dir| @dir = dir; example.run } }

  let(:log) { StringIO.new }

  # The real config/settings.yml (real selectors) with output redirected to a temp dir.
  def config(**extra)
    overrides = {
      "source" => { "delay" => 0, "max_pages" => 5 },
      "database" => { "path" => File.join(@dir, "items.sqlite3") },
      "output" => { "directory" => File.join(@dir, "output") }
    }
    WebDataCollector::Configurator.new(WebDataCollector::Configurator::DEFAULT_PATH, env: {},
                                       overrides: overrides.merge(extra) { |_k, a, b| a.merge(b) })
  end

  def engine(fetcher: books_fetcher, **extra)
    described_class.new(config: config(**extra), logger: string_logger(log), fetcher: fetcher)
  end

  it "runs the whole process: parse -> process -> SQLite -> export" do
    summary = engine.run

    expect(summary.pages).to eq(2)
    expect(summary.fetched).to eq(6)
    expect(summary.duplicates).to eq(1)
    expect(summary.processed).to eq(5)
    expect(summary.inserted).to eq(5)
    expect(summary.db_total).to eq(5)
    expect(summary.exports.map { |p| File.basename(p) }).to eq(%w[items.json items.csv])
    summary.exports.each { |path| expect(File).to exist(path) }

    exported = JSON.parse(File.read(summary.exports.first, encoding: "UTF-8"))
    expect(exported.map { |i| i["price"] }).to eq(exported.map { |i| i["price"] }.sort) # sort_by price asc
  end

  it "does not duplicate records on a second run" do
    engine.run
    second = engine.run
    expect(second.inserted).to eq(0)
    expect(second.updated).to eq(5)
    expect(second.db_total).to eq(5)
  end

  it "applies filters from the configuration" do
    summary = engine("processing" => { "filters" => [{ "field" => "rating", "op" => "gte", "value" => 3 }] }).run
    expect(summary.processed).to eq(3)
    expect(summary.filtered_out).to eq(2)
  end

  it "uses export formats passed at run time" do
    summary = engine.run(formats: %w[yaml])
    expect(summary.exports.map { |p| File.basename(p) }).to eq(%w[items.yaml])
  end

  it "logs the main stages" do
    engine.run
    expect(log.string).to include("started", "Source URL: https://books.toscrape.com/catalogue/page-1.html",
                                  "Fetched 6 item(s)", "5 inserted", "Finished successfully")
  end

  it "logs and re-raises network errors" do
    expect { engine(fetcher: FakeFetcher.new).run }.to raise_error(WebDataCollector::NetworkError)
    expect(log.string).to include("ERROR", "Run failed (NetworkError)")
  end

  it "downloads images in parallel threads when enabled" do
    fetcher = books_fetcher
    def fetcher.fetch(url)
      return WebDataCollector::Response.new("JPEGDATA", url, nil) if url.end_with?(".jpg")

      super
    end
    summary = engine(fetcher: fetcher, "images" => { "enabled" => true, "directory" => File.join(@dir, "img"),
                                                      "threads" => 3 }).run
    expect(summary.images.downloaded).to eq(5)
    expect(Dir[File.join(@dir, "img", "*.jpg")].size).to eq(5)
  end
end
