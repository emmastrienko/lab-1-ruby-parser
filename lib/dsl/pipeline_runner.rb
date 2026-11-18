# frozen_string_literal: true

module WebDataCollector
  module DSL
    # Executes a validated Pipeline using only Part I components:
    # SimpleWebsiteParser -> ItemProcessor -> [ImageDownloader] -> DatabaseConnector -> Exporters.
    # Any failure is reported as StageError naming the stage that failed.
    class PipelineRunner
      Result = Struct.new(:pipeline, :pages, :fetched, :skipped, :duplicates, :filtered_out, :processed,
                          :storage, :exports, :images, :duration, keyword_init: true) do
        def to_s
          lines = [
            "Pipeline '#{pipeline}'",
            "  Pages fetched:    #{pages}",
            "  Items extracted:  #{fetched} (invalid elements skipped: #{skipped})",
            "  After processing: #{processed} (duplicates: #{duplicates}, filtered out: #{filtered_out})"
          ]
          if storage
            lines << "  SQLite:           #{storage[:inserted]} new, #{storage[:updated]} updated " \
                     "(table '#{storage[:table]}' now has #{storage[:total]} rows)"
          end
          lines << "  Exported to:      #{exports.empty? ? '-' : exports.join(', ')}"
          lines << "  Images:           #{images.downloaded} downloaded, #{images.failed} failed" if images
          lines << "  Duration:         #{format('%.2f', duration)} s"
          lines.join("\n")
        end
      end

      attr_reader :pipeline

      def initialize(pipeline, logger: Logger.new(nil), fetcher: nil)
        @pipeline = pipeline
        @logger = logger
        @fetcher = fetcher
      end

      def run
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        @logger.info("=== Pipeline '#{pipeline.name}' started ===")
        pipeline.validate!
        @logger.info("Source URL: #{pipeline.source_url}")

        parser = stage(:parse) { build_parser }
        fetched = stage(:parse) { parser.parse }
        @logger.info("Fetched #{fetched.size} item(s) from #{parser.stats[:pages]} page(s)")

        processed = stage(:filter) { build_processor.call(fetched) }
        items = processed.collection
        @logger.info("Filters kept #{items.size} of #{fetched.size - processed.duplicates_removed} unique item(s)")

        images = pipeline.images ? stage(:images) { download_images(items) } : nil
        storage = pipeline.storage ? stage(:save) { save(items) } : nil
        exports = stage(:export) { export(items) }

        duration = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
        @logger.info("=== Pipeline '#{pipeline.name}' finished in #{format('%.2f', duration)} s ===")
        Result.new(pipeline: pipeline.name, pages: parser.stats[:pages], fetched: fetched.size,
                   skipped: parser.stats[:skipped], duplicates: processed.duplicates_removed,
                   filtered_out: processed.filtered_out, processed: items.size, storage: storage,
                   exports: exports, images: images, duration: duration)
      rescue Error => e
        @logger.error("Pipeline '#{pipeline.name}' failed: #{e.message}")
        raise
      end

      private

      def stage(name)
        @logger.debug("Stage #{name}")
        yield
      rescue StageError, PipelineValidationError
        raise
      rescue Error => e
        raise StageError.new(name, e)
      end

      def build_parser
        SimpleWebsiteParser.new(
          url: pipeline.source_url, item_selector: pipeline.item_selector, fields: pipeline.fields,
          next_page_selector: pipeline.next_page_selector, max_pages: pipeline.max_pages,
          delay: pipeline.delay, timeout: pipeline.timeout, retries: pipeline.retries,
          user_agent: pipeline.user_agent, respect_robots: pipeline.respect_robots,
          fetcher: @fetcher, logger: @logger
        )
      end

      def build_processor
        ItemProcessor.new(filters: pipeline.filters, unique_by: pipeline.dedupe_key,
                          sort_by: pipeline.sort_field, sort_order: pipeline.sort_order,
                          limit: pipeline.limit, logger: @logger)
      end

      def download_images(items)
        options = pipeline.images
        factory = @fetcher ? -> { @fetcher } : -> { HttpFetcher.new(timeout: pipeline.timeout, logger: @logger) }
        ImageDownloader.new(directory: WebDataCollector.resolve_path(options[:directory]), field: options[:field],
                            threads: options[:threads], fetcher_factory: factory, logger: @logger).call(items)
      end

      def save(items)
        storage = pipeline.storage
        DatabaseConnector.open(path: WebDataCollector.resolve_path(storage[:path]), table: storage[:table],
                               unique_by: storage[:unique_by], logger: @logger) do |db|
          db.save(items).merge(table: storage[:table], total: db.count)
        end
      end

      def export(items)
        pipeline.exports.map do |export|
          path = WebDataCollector.resolve_path(export[:path])
          Exporters.build(export[:format], path: path, logger: @logger).export(items)
        end
      end
    end
  end
end
