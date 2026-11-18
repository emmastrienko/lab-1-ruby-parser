# frozen_string_literal: true

module WebDataCollector
  module DSL
    # Plain configuration object produced by the DSL. It holds *what* to do;
    # PipelineRunner decides *how* by delegating to Part I components.
    class Pipeline
      STORAGE_TYPES = %i[sqlite].freeze

      attr_reader :name, :fields, :filters, :exports
      attr_accessor :source_url, :item_selector, :next_page_selector, :max_pages, :delay, :timeout,
                    :retries, :user_agent, :respect_robots, :sort_field, :sort_order, :limit,
                    :unique_by, :storage, :images

      def initialize(name)
        @name = name.to_s
        @fields = []
        @filters = []
        @exports = []
        @max_pages = 1
        @delay = 1.0
        @timeout = 15
        @retries = 2
        @respect_robots = true
        @sort_order = :asc
      end

      def field_names = fields.map(&:name)

      # Key used to drop duplicates inside one run: explicit `unique_by` or the storage key.
      def dedupe_key = unique_by || storage&.dig(:unique_by)

      def valid? = problems.empty?

      def validate!
        list = problems
        raise PipelineValidationError.new(list, "Invalid pipeline '#{name}'") if list.any?

        self
      end

      def problems
        list = []
        list << "pipeline name must not be empty" if name.strip.empty?
        source_problems(list)
        field_problems(list)
        processing_problems(list)
        storage_problems(list)
        export_problems(list)
        if storage.nil? && exports.empty?
          list << "neither `save_to` nor `export` is defined — results would be discarded"
        end
        list
      end

      def to_h
        {
          name: name, source: source_url, items: item_selector, next_page: next_page_selector,
          pages: max_pages, delay: delay, fields: fields.map(&:to_h), filters: filters.map(&:description),
          sort: sort_field && { field: sort_field, order: sort_order }, limit: limit,
          unique_by: dedupe_key, storage: storage, exports: exports, images: images
        }
      end

      private

      def source_problems(list)
        if WebDataCollector.blank?(source_url)
          list << "source URL is not defined (use `source \"https://...\"`)"
        elsif !UrlValidator.valid?(source_url)
          list << "source URL #{source_url.inspect} is not a valid http(s) URL"
        end
        list << "timeout must be a positive number" unless timeout.is_a?(Numeric) && timeout.positive?
        list << "pages must be a positive integer" unless max_pages.is_a?(Integer) && max_pages.positive?
        list << "delay must be a non-negative number" unless delay.is_a?(Numeric) && delay >= 0
      end

      def field_problems(list)
        if WebDataCollector.blank?(item_selector)
          list << "item selector is not defined (use `items \"css selector\"`)"
        elsif (error = FieldDefinition.selector_error(item_selector))
          list << "invalid item selector #{item_selector.inspect} (#{error})"
        end
        if next_page_selector && (error = FieldDefinition.selector_error(next_page_selector))
          list << "invalid next_page selector #{next_page_selector.inspect} (#{error})"
        end
        list << "no fields defined (add `field` declarations inside `extract do ... end`)" if fields.empty?
        fields.each { |field| list.concat(field.problems) }
        duplicates = field_names.tally.select { |_, n| n > 1 }.keys
        list << "duplicate field(s): #{duplicates.join(', ')}" if duplicates.any?
      end

      def processing_problems(list)
        filters.each do |filter|
          next if filter.field.nil? || field_names.include?(filter.field)

          list << "filter [#{filter.description}] references unknown field :#{filter.field}"
        end
        if sort_field && !field_names.include?(sort_field)
          list << "sort_by references unknown field :#{sort_field}"
        end
        list << "sort order must be :asc or :desc" unless %i[asc desc].include?(sort_order)
        list << "limit must be a positive integer" unless limit.nil? || (limit.is_a?(Integer) && limit.positive?)
        list << "unique_by references unknown field :#{unique_by}" if unique_by && !field_names.include?(unique_by)
        if images && !field_names.include?(images[:field])
          list << "download_images references unknown field :#{images[:field]}"
        end
      end

      def storage_problems(list)
        return unless storage

        unless STORAGE_TYPES.include?(storage[:type])
          list << "unsupported storage type #{storage[:type].inspect} (supported: #{STORAGE_TYPES.join(', ')})"
          return
        end
        begin
          DatabaseConnector.new(path: storage[:path], table: storage[:table], unique_by: storage[:unique_by])
        rescue ConfigurationError => e
          list.concat(e.problems)
        end
        unless field_names.include?(storage[:unique_by])
          list << "save_to unique key :#{storage[:unique_by]} is not one of the extracted fields"
        end
      end

      def export_problems(list)
        exports.each do |export|
          if Exporters.supported?(export[:format])
            path = WebDataCollector.blank?(export[:path]) ? "" : WebDataCollector.resolve_path(export[:path])
            path = "#{path}/" if export[:path].to_s.end_with?("/", "\\")
            list.concat(Exporters.exporter_class(export[:format]).path_problems(path))
          else
            list << "unsupported export format #{export[:format].inspect} " \
                    "(supported: #{Exporters.supported_formats.join(', ')})"
          end
        end
      end
    end
  end
end
