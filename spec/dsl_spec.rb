# frozen_string_literal: true

RSpec.describe "Pipeline DSL" do
  let(:dsl) { WebDataCollector::DSL }

  def define(name = "Test", &block) = WebDataCollector.pipeline(name, &block)

  def minimal(&extra)
    define do
      source "https://books.toscrape.com/catalogue/page-1.html"
      items "article.product_pod"
      extract { field :url, selector: "h3 a", attribute: "href" }
      export :json, path: "output/test.json"
      instance_eval(&extra) if extra
    end
  end

  describe "building the configuration" do
    subject(:pipeline) do
      define "Books" do
        source "https://books.toscrape.com/catalogue/page-1.html", timeout: 5, retries: 1
        items "article.product_pod"
        next_page "li.next a"
        pages 3
        delay 0.2

        extract do
          field :title, selector: "h3 a", attribute: "title", required: true
          field :url, selector: "h3 a", attribute: "href", transform: :absolute_url
          field :price, selector: ".price_color", transform: :price
          field :in_stock, selector: ".availability" do |text|
            text.include?("In stock")
          end
        end

        filter :price do |value|
          value > 10
        end
        filter :title, contains: "the"
        reject { |item| item.price > 1000 }
        sort_by :price, :desc
        limit 10

        save_to :sqlite, table: "books", path: "data/books.sqlite3", unique_by: :url
        export :json, path: "output/books.json"
        export :csv, path: "output/books.csv"
      end
    end

    it "returns a Pipeline object holding all parameters" do
      expect(pipeline).to be_a(WebDataCollector::DSL::Pipeline)
      expect(pipeline.name).to eq("Books")
      expect(pipeline.source_url).to eq("https://books.toscrape.com/catalogue/page-1.html")
      expect([pipeline.timeout, pipeline.retries, pipeline.max_pages, pipeline.delay]).to eq([5, 1, 3, 0.2])
      expect(pipeline.item_selector).to eq("article.product_pod")
      expect(pipeline.next_page_selector).to eq("li.next a")
      expect(pipeline.field_names).to eq(%i[title url price in_stock])
      expect(pipeline.fields.first).to be_required
      expect(pipeline.filters.size).to eq(3)
      expect([pipeline.sort_field, pipeline.sort_order, pipeline.limit]).to eq([:price, :desc, 10])
      expect(pipeline.storage).to eq(type: :sqlite, table: "books", path: "data/books.sqlite3", unique_by: :url)
      expect(pipeline.exports).to eq([{ format: :json, path: "output/books.json" },
                                      { format: :csv, path: "output/books.csv" }])
      expect(pipeline).to be_valid
    end

    it "stores filter blocks that work on items" do
      cheap = WebDataCollector::Item.new(title: "the cheap", price: 5.0)
      good = WebDataCollector::Item.new(title: "the good", price: 50.0)
      expect(pipeline.filters.map { |f| f.call(cheap) }).to eq([false, true, true])
      expect(pipeline.filters.all? { |f| f.call(good) }).to be(true)
    end

    it "exposes a readable hash form" do
      expect(pipeline.to_h).to include(name: "Books", pages: 3, unique_by: :url)
    end
  end

  describe "DSL errors" do
    it "rejects unknown keywords" do
      expect { define { sourse "https://x.com" } }.to raise_error(dsl::DSLError, /unknown DSL keyword `sourse`/)
    end

    it "rejects unknown keywords inside extract" do
      expect { define { extract { feild :x, selector: ".x" } } }
        .to raise_error(dsl::DSLError, /inside `extract`/)
    end

    it "rejects unknown field options" do
      expect { define { extract { field :x, selector: ".x", colour: "red" } } }
        .to raise_error(dsl::DSLError, /unknown option/)
    end

    it "requires a block or condition for filter" do
      expect { define { filter :price } }.to raise_error(dsl::DSLError, /needs a block/)
    end

    it "requires a block for pipeline" do
      expect { WebDataCollector.pipeline("x") }.to raise_error(dsl::DSLError, /requires a do/)
    end
  end

  describe "validation" do
    def problems(&block) = define(&block).problems.join("\n")

    it "accepts a minimal pipeline" do
      expect(minimal.problems).to be_empty
    end

    it "reports a missing source, items and fields" do
      text = problems { export :json, path: "output/x.json" }
      expect(text).to include("source URL is not defined", "item selector is not defined", "no fields defined")
    end

    it "reports invalid URL, selectors, storage, export format and path" do
      text = problems do
        source "htp:/broken"
        items "article["
        extract { field :x, selector: "p[" }
        save_to :mongodb
        export :xml, path: "out.xml"
        export :json, path: "output/"
      end
      expect(text).to include("not a valid http(s) URL", "invalid item selector", "invalid CSS selector",
                              "unsupported storage type :mongodb", "unsupported export format :xml",
                              "is a directory")
    end

    it "reports filters and sorting on unknown fields" do
      text = minimal do
        filter :prise, gt: 1
        sort_by :rating
      end.problems.join("\n")
      expect(text).to include("unknown field :prise", "sort_by references unknown field :rating")
    end

    it "requires somewhere to put the results" do
      pipeline = define do
        source "https://x.com/"
        items "li"
        extract { field :url, selector: "a" }
      end
      expect(pipeline.problems).to include(/neither `save_to` nor `export`/)
    end

    it "raises PipelineValidationError from validate!" do
      expect { define { export :json }.validate! }
        .to raise_error(dsl::PipelineValidationError, /Invalid pipeline 'Test'/)
    end
  end

  describe ".load_file" do
    around { |example| with_tmpdir { |dir| @dir = dir; example.run } }

    it "loads the demo DSL file" do
      pipelines = dsl.load_file(File.join(WebDataCollector.root, "dsl", "books_pipeline.rb"))
      expect(pipelines.size).to eq(1)
      expect(pipelines.first.name).to eq("Books to Scrape: Mystery")
      expect(pipelines.first.field_names).to include(:title, :url, :price, :in_stock)
      expect(pipelines.first).to be_valid
    end

    it "reports a missing file" do
      expect { dsl.load_file(File.join(@dir, "none.rb")) }.to raise_error(dsl::DSLError, /not found/)
    end

    it "reports Ruby syntax errors" do
      path = File.join(@dir, "broken.rb")
      File.write(path, "pipeline 'x' do\n  source 'https://x.com'\n")
      expect { dsl.load_file(path) }.to raise_error(dsl::DSLError, /syntax error/)
    end

    it "reports a file without pipelines" do
      path = File.join(@dir, "empty.rb")
      File.write(path, "# nothing here\n")
      expect { dsl.load_file(path) }.to raise_error(dsl::DSLError, /no pipelines defined/)
    end
  end
end
