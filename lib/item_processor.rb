# frozen_string_literal: true

module WebDataCollector
  # Post-processing of parsed items, shared by Engine (YAML) and PipelineRunner (DSL):
  #   1. de-duplicate by a key field
  #   2. apply filters (logical AND, in declaration order)
  #   3. sort
  #   4. limit
  class ItemProcessor
    Result = Struct.new(:collection, :input_count, :duplicates_removed, :filtered_out, :limited_out,
                        keyword_init: true)

    def initialize(filters: [], unique_by: nil, sort_by: nil, sort_order: :asc, limit: nil,
                   logger: Logger.new(nil))
      @filters = filters
      @unique_by = unique_by&.to_sym
      @sort_by = sort_by&.to_sym
      @sort_order = (sort_order || :asc).to_sym
      @limit = limit
      @logger = logger
    end

    def call(items)
      current = ItemCollection.wrap(items)
      input_count = current.size

      if @unique_by
        current = current.uniq_by(@unique_by)
      end
      duplicates = input_count - current.size

      before_filters = current.size
      @filters.each do |filter|
        count = current.size
        current = current.select { |item| safe_call(filter, item) }
        @logger.debug("Filter [#{filter.description}]: #{count} -> #{current.size}")
      end
      filtered_out = before_filters - current.size

      current = current.sort_by_field(@sort_by, @sort_order) if @sort_by

      limited_out = 0
      if @limit && current.size > @limit
        limited_out = current.size - @limit
        current = ItemCollection.new(current.first(@limit))
      end

      Result.new(collection: current, input_count: input_count, duplicates_removed: duplicates,
                 filtered_out: filtered_out, limited_out: limited_out)
    end

    private

    # A broken user filter must not crash the whole run: the item is excluded and a warning logged.
    def safe_call(filter, item)
      filter.call(item)
    rescue StandardError => e
      @logger.warn("Filter [#{filter.description}] raised #{e.class}: #{e.message} — item excluded: #{item}")
      false
    end
  end
end
