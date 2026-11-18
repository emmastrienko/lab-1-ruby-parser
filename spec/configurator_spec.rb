# frozen_string_literal: true

RSpec.describe WebDataCollector::Configurator do
  around { |example| with_tmpdir { |dir| @dir = dir; example.run } }

  let(:valid) do
    {
      "source" => { "url" => "https://books.toscrape.com/catalogue/page-1.html" },
      "parser" => { "item_selector" => "article.product_pod",
                    "fields" => [{ "name" => "url", "selector" => "h3 a", "attribute" => "href" }] },
      "database" => { "path" => "data/test.sqlite3", "table" => "items" },
      "output" => { "directory" => "output" }
    }
  end

  def write_config(data, name = "settings.yml")
    path = File.join(@dir, name)
    File.write(path, data.is_a?(String) ? data : data.to_yaml)
    path
  end

  it "loads the project configuration file" do
    config = described_class.load
    expect(config.dig("source", "url")).to start_with("https://books.toscrape.com/")
    expect(config.field_definitions.map(&:name)).to include(:title, :url, :price)
    expect(config.formats).to eq(%i[json csv])
  end

  it "fills in defaults" do
    config = described_class.new(write_config(valid), env: {})
    expect(config.dig("source", "timeout")).to eq(15)
    expect(config.dig("application", "log_level")).to eq("info")
  end

  it "accepts the short `output.format` form" do
    config = described_class.new(write_config(valid.merge("output" => { "directory" => "o", "format" => "csv" })), env: {})
    expect(config.formats).to eq([:csv])
  end

  it "applies config/settings.local.yml and environment overrides" do
    path = write_config(valid)
    write_config({ "source" => { "max_pages" => 7 } }, "settings.local.yml")
    config = described_class.new(path, env: { "WDC_DATABASE_PATH" => "/tmp/other.sqlite3", "WDC_LOG_LEVEL" => "debug" })
    expect(config.dig("source", "max_pages")).to eq(7)
    expect(config.dig("database", "path")).to eq("/tmp/other.sqlite3")
    expect(config.dig("application", "log_level")).to eq("debug")
  end

  it "fails when the file is missing" do
    expect { described_class.new(File.join(@dir, "nope.yml")) }
      .to raise_error(WebDataCollector::ConfigurationError, /not found/)
  end

  it "fails on YAML syntax errors" do
    expect { described_class.new(write_config("source: [unclosed")) }
      .to raise_error(WebDataCollector::ConfigurationError, /YAML syntax error/)
  end

  it "lists all missing required parameters" do
    error = begin
      described_class.new(write_config({ "application" => { "name" => "x" } }), env: {})
    rescue WebDataCollector::ConfigurationError => e
      e
    end
    expect(error.problems).to include("missing required parameter 'source.url'",
                                      "missing required parameter 'parser.fields'")
  end

  it "validates values" do
    bad = valid.merge(
      "source" => { "url" => "not a url", "timeout" => -1, "max_pages" => 0 },
      "application" => { "log_level" => "loud" },
      "output" => { "directory" => "o", "formats" => ["xml"] },
      "processing" => { "filters" => [{ "field" => "price", "op" => "approx" }] }
    )
    bad["parser"] = { "item_selector" => "a", "fields" => [{ "name" => "x", "selector" => ".x", "transform" => "magic" }] }

    expect { described_class.new(write_config(bad), env: {}) }.to raise_error(WebDataCollector::ConfigurationError) { |e|
      text = e.problems.join("\n")
      expect(text).to include("source.url", "source.timeout", "source.max_pages", "log_level",
                              "unsupported output format", "unknown filter operator", "unknown transform")
    }
  end
end
