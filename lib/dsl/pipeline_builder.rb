# frozen_string_literal: true

module WebDataCollector
  module DSL
    # Receiver of the `extract do ... end` block. Only `field` is allowed here.
    class FieldsBuilder
      def initialize(pipeline)
        @pipeline = pipeline
      end

      # field :price, selector: ".price_color", transform: :price
      # field :in_stock, selector: ".availability" do |text| text.include?("In stock") end
      def field(name, selector: nil, **options, &block)
        unknown = options.keys - FieldDefinition::OPTIONS
        if unknown.any?
          raise DSLError, "field #{name.inspect}: unknown option(s) #{unknown.join(', ')} " \
                          "(allowed: #{(FieldDefinition::OPTIONS - %i[name selector]).join(', ')})"
        end

        @pipeline.fields << FieldDefinition.new(name: name, selector: selector, **options, &block)
      end

      def method_missing(name, *_args, &_block)
        raise DSLError, "unknown keyword `#{name}` inside `extract` (only `field` is allowed)"
      end

      def respond_to_missing?(*) = false
    end

    # Receiver of the `pipeline "Name" do ... end` block. Every DSL keyword is an
    # explicit method that records a value into the Pipeline object; nothing runs here.
    class PipelineBuilder
      KEYWORDS = %i[source items next_page pages delay extract filter reject sort_by limit unique_by
                    save_to export download_images].freeze

      def initialize(name)
        @pipeline = Pipeline.new(name)
      end

      def build(&block)
        raise DSLError, "pipeline '#{@pipeline.name}' requires a do ... end block" unless block

        instance_eval(&block)
        @pipeline
      rescue ArgumentError => e
        raise DSLError, "pipeline '#{@pipeline.name}': #{e.message}"
      end

      # source "https://...", timeout: 10, retries: 1, user_agent: "...", respect_robots: true
      def source(url, timeout: nil, retries: nil, user_agent: nil, respect_robots: nil)
        @pipeline.source_url = url
        @pipeline.timeout = timeout unless timeout.nil?
        @pipeline.retries = retries unless retries.nil?
        @pipeline.user_agent = user_agent unless user_agent.nil?
        @pipeline.respect_robots = respect_robots unless respect_robots.nil?
      end

      # CSS selector of one record on the page.
      def items(selector)
        @pipeline.item_selector = selector
      end

      # CSS selector of the pagination link.
      def next_page(selector)
        @pipeline.next_page_selector = selector
      end

      def pages(count)
        @pipeline.max_pages = count
      end

      def delay(seconds)
        @pipeline.delay = seconds
      end

      def extract(&block)
        raise DSLError, "`extract` requires a block with `field` declarations" unless block

        FieldsBuilder.new(@pipeline).instance_eval(&block)
      end

      # filter :price do |value| value > 0 end        — keep items whose field satisfies the block
      # filter do |item| item.rating >= 4 end         — keep items satisfying a record-level block
      # filter :rating, gte: 3                        — shorthand with an operator
      def filter(field = nil, **condition, &block)
        @pipeline.filters << build_filter(field, condition, block, negate: false)
      end

      # Opposite of filter: drop items matching the condition.
      def reject(field = nil, **condition, &block)
        @pipeline.filters << build_filter(field, condition, block, negate: true)
      end

      def sort_by(field, order = :asc)
        @pipeline.sort_field = field.to_sym
        @pipeline.sort_order = order.to_sym
      end

      def limit(count)
        @pipeline.limit = count
      end

      def unique_by(field)
        @pipeline.unique_by = field.to_sym
      end

      def save_to(type, table: "items", path: "data/items.sqlite3", unique_by: :url)
        @pipeline.storage = { type: type.to_sym, table: table.to_s, path: path.to_s, unique_by: unique_by.to_sym }
      end

      def export(format, path: nil)
        path ||= "output/#{slug}.#{format}"
        @pipeline.exports << { format: format.to_s.downcase.to_sym, path: path.to_s }
      end

      def download_images(field: :image_url, to: "output/images", threads: 4)
        @pipeline.images = { field: field.to_sym, directory: to.to_s, threads: threads }
      end

      def method_missing(name, *_args, &_block)
        raise DSLError, "unknown DSL keyword `#{name}` in pipeline '#{@pipeline.name}' " \
                        "(available: #{KEYWORDS.join(', ')})"
      end

      def respond_to_missing?(*) = false

      private

      def build_filter(field, condition, block, negate:)
        keyword = negate ? "reject" : "filter"
        if block && condition.any?
          raise DSLError, "`#{keyword}` takes either a block or an operator condition, not both"
        end

        filter =
          if block
            Filter.new(field: field, &block)
          elsif field && condition.size == 1
            Filter.condition(field, *condition.first)
          else
            raise DSLError, "`#{keyword}` needs a block (`#{keyword} :price do |v| v > 0 end`) " \
                            "or one condition (`#{keyword} :price, gt: 0`)"
          end
        negate ? filter.negated : filter
      end

      def slug
        s = @pipeline.name.downcase.gsub(/[^a-z0-9]+/, "_").gsub(/\A_+|_+\z/, "")
        s.empty? ? "pipeline" : s
      end
    end
  end
end
