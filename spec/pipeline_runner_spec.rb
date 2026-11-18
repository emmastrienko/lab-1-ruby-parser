# frozen_string_literal: true

RSpec.describe WebDataCollector::DSL::PipelineRunner do
  around { |example| with_tmpdir { |dir| @dir = dir; example.run } }

  let(:log) { StringIO.new }
  let(:mystery_fetcher) do
    FakeFetcher.new(SpecHelpers::MYSTERY_URL => fixture("books_page1.html"),
                    SpecHelpers::MYSTERY_PAGE2_URL => fixture("books_page2.html"))
  end

  # The demo DSL file, with storage/export redirected into the temp directory.
  let(:pipeline) do
    pipeline = WebDataCollector::DSL.load_file(File.join(WebDataCollector.root, "dsl", "books_pipeline.rb")).first
    pipeline.delay = 0
    pipeline.storage[:path] = File.join(@dir, "items.sqlite3")
    pipeline.exports.each { |e| e[:path] = File.join(@dir, File.basename(e[:path])) }
    pipeline
  end

  def run(pipe = pipeline, fetcher: mystery_fetcher)
    described_class.new(pipe, logger: string_logger(log), fetcher: fetcher).run
  end

  it "runs the full cycle from DSL description to stored and exported results" do
    result = run

    expect(result.pages).to eq(2)
    expect(result.fetched).to eq(6)
    expect(result.duplicates).to eq(1)
    expect(result.processed).to eq(3) # rating >= 3 only
    expect(result.storage).to include(inserted: 3, updated: 0, table: "mystery_books", total: 3)
    expect(result.exports.map { |p| File.basename(p) }).to eq(%w[mystery_books.json mystery_books.csv])

    exported = JSON.parse(File.read(File.join(@dir, "mystery_books.json"), encoding: "UTF-8"))
    expect(exported.map { |i| i["title"] })
      .to eq(["Sapiens: A Brief History of Humankind", "A Light in the Attic", "Sharp Objects"]) # price desc
    expect(exported.map { |i| i["rating"] }).to all(be >= 3)
    expect(exported.map { |i| i["in_stock"] }).to all(be(true))
  end

  it "uses the Part I DatabaseConnector (data readable through it, no duplicates on re-run)" do
    run
    second = run
    expect(second.storage).to include(inserted: 0, updated: 3, total: 3)

    WebDataCollector::DatabaseConnector.open(path: File.join(@dir, "items.sqlite3"), table: "mystery_books") do |db|
      expect(db.all.map(&:rating)).to all(be >= 3)
    end
  end

  it "refuses to run an invalid pipeline" do
    pipeline.source_url = nil
    expect { run }.to raise_error(WebDataCollector::DSL::PipelineValidationError, /source URL is not defined/)
    expect(mystery_fetcher.requests).to be_empty
  end

  it "reports which stage failed" do
    expect { run(fetcher: FakeFetcher.new) }.to raise_error(WebDataCollector::DSL::StageError) { |e|
      expect(e.stage).to eq(:parse)
      expect(e.original).to be_a(WebDataCollector::NetworkError)
    }
    expect(log.string).to include("ERROR", "stage 'parse' failed")
  end

  it "logs the run" do
    run
    expect(log.string).to include("Pipeline 'Books to Scrape: Mystery' started", "finished")
  end
end
