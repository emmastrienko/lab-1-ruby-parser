# frozen_string_literal: true

require "csv"

RSpec.describe WebDataCollector::Exporters do
  let(:items) do
    WebDataCollector::ItemCollection.new([
      WebDataCollector::Item.new(title: "Кобзар", url: "https://x/1", price: 51.77, tags: %w[poetry classic]),
      WebDataCollector::Item.new(title: "B", url: "https://x/2", price: 2.0)
    ])
  end

  around { |example| with_tmpdir { |dir| @dir = dir; example.run } }

  it "exports JSON" do
    path = described_class.build(:json, path: File.join(@dir, "out", "items.json")).export(items)
    data = JSON.parse(File.read(path, encoding: "UTF-8"))
    expect(data.size).to eq(2)
    expect(data.first).to include("title" => "Кобзар", "price" => 51.77, "tags" => %w[poetry classic])
    expect(data.first).to have_key("scraped_at")
  end

  it "exports CSV with a header row and UTF-8 BOM" do
    path = described_class.build(:csv, path: File.join(@dir, "items.csv")).export(items)
    rows = CSV.read(path, headers: true, encoding: "bom|utf-8")
    expect(rows.headers).to eq(%w[title url price tags scraped_at])
    expect(rows.first["title"]).to eq("Кобзар")
    expect(rows.first["tags"]).to eq("poetry; classic")
    expect(rows[1]["tags"]).to be_nil
  end

  it "exports YAML" do
    path = described_class.build(:yaml, path: File.join(@dir, "items.yaml")).export(items)
    data = YAML.safe_load_file(path)
    expect(data.map { |h| h["url"] }).to eq(%w[https://x/1 https://x/2])
  end

  it "exports an empty collection" do
    path = described_class.build(:json, path: File.join(@dir, "empty.json")).export([])
    expect(JSON.parse(File.read(path))).to eq([])
  end

  it "rejects unsupported formats" do
    expect { described_class.build(:xml, path: "x.xml") }
      .to raise_error(WebDataCollector::ConfigurationError, /unsupported export format/)
  end

  it "rejects invalid paths" do
    expect { described_class.build(:json, path: "") }.to raise_error(WebDataCollector::ConfigurationError, /empty/)
    expect { described_class.build(:json, path: @dir) }.to raise_error(WebDataCollector::ConfigurationError, /directory/)
    expect { described_class.build(:json, path: "out/items.csv") }
      .to raise_error(WebDataCollector::ConfigurationError, /must end with \.json/)
    expect { described_class.build(:csv, path: "out/it?ms.csv") }
      .to raise_error(WebDataCollector::ConfigurationError, /forbidden characters/)
  end

  it "wraps file system errors into ExportError" do
    blocker = File.join(@dir, "file.txt")
    File.write(blocker, "x")
    exporter = described_class.build(:json, path: File.join(blocker, "items.json"))
    expect { exporter.export(items) }.to raise_error(WebDataCollector::ExportError)
  end
end
