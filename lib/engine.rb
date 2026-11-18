# frozen_string_literal: true

module WebDataCollector
  # Coordinates one run of the YAML-configured collector:
  #   config -> parser -> ItemCollection -> processing -> [images] -> SQLite -> export -> summary
  class Engine
    Summary = Struct.new(:source, :pages, :fetched, :skipped, :duplicates, :filtered_out, :processed,
                         :inserted, :updated, :db_skipped, :db_total, :table, :exports, :images,
                         :duration, keyword_init: true) do
      def to_s
        lines = [
          "Run summary",
          "  Source:           #{source}",
          "  Pages fetched:    #{pages}",
          "  Items extracted:  #{fetched} (invalid elements skipped: #{skipped})",
          "  After processing: #{processed} (duplicates: #{duplicates}, filtered out: #{filtered_out})",
          "  SQLite:           #{inserted} new, #{updated} updated, #{db_skipped} skipped " \
          "(table '#{table}' now has #{db_total} rows)",
          "  Exported to:      #{exports.empty? ? '-' : exports.join(', ')}"
        ]
        lines << "  Images:           #{images.downloaded} downloaded, #{images.failed} failed" if images
        lines << "  Duration:         #{format('%.2f', duration)} s"
        lines.join("\n")
      end
    end

    attr_reader :config, :logger

    def initialize(config: nil, config_path: Configurator::DEFAULT_PATH, logger: nil, fetcher: nil)
      @config = config || Configurator.load(config_path)
      @logger = logger || AppLogger.build(level: @config.dig("application", "log_level"),
                                          file: @config.resolve(@config.dig("application", "log_file")),
                                          stdout: @config.dig("application", "log_to_stdout"))
      @fetcher = fetcher
    end

    def run(formats: nil)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      logger.info("=== #{config.dig('application', 'name')} started ===")
      logger.info("Source URL: #{config.dig('source', 'url')}")

      parser = build_parser
      fetched = parser.parse
      logger.info("Fetched #{fetched.size} item(s) from #{parser.stats[:pages]} page(s); " \
                  "#{parser.stats[:skipped]} invalid element(s) skipped")

      processed = build_processor.call(fetched)
      items = processed.collection
      logger.info("After processing: #{items.size} item(s) " \
                  "(duplicates removed: #{processed.duplicates_removed}, filtered out: #{processed.filtered_out})")
      logger.warn("Nothing left to save after processing") if items.empty?

      images = download_images(items)
      saved, total = save(items)
      exports = export(items, formats)

      duration = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
      logger.info("=== Finished successfully in #{format('%.2f', duration)} s ===")

      Summary.new(source: config.dig("source", "url"), pages: parser.stats[:pages], fetched: fetched.size,
                  skipped: parser.stats[:skipped], duplicates: processed.duplicates_removed,
                  filtered_out: processed.filtered_out, processed: items.size,
                  inserted: saved[:inserted], updated: saved[:updated], db_skipped: saved[:skipped],
                  db_total: total, table: config.dig("database", "table"), exports: exports,
                  images: images, duration: duration)
    rescue Error => e
      logger.error("Run failed (#{e.class.name.split('::').last}): #{e.message}")
      raise
    rescue StandardError => e
      logger.fatal("Unexpected error: #{e.class}: #{e.message}")
      logger.debug(e.backtrace&.join("\n"))
      raise
    end

    private

    def build_parser
      source = config.dig("source")
      SimpleWebsiteParser.new(
        url: source["url"], item_selector: config.dig("parser", "item_selector"),
        fields: config.field_definitions, next_page_selector: config.dig("parser", "next_page_selector"),
        max_pages: source["max_pages"], delay: source["delay"], timeout: source["timeout"],
        retries: source["retries"], user_agent: source["user_agent"],
        respect_robots: source["respect_robots"], fetcher: @fetcher, logger: logger
      )
    end

    def build_processor
      processing = config.dig("processing")
      ItemProcessor.new(filters: config.filters, unique_by: processing["unique_by"],
                        sort_by: processing["sort_by"], sort_order: processing["sort_order"],
                        limit: processing["limit"], logger: logger)
    end

    def download_images(items)
      images = config.dig("images")
      return nil unless images["enabled"]

      source = config.dig("source")
      factory = @fetcher ? -> { @fetcher } : lambda {
        HttpFetcher.new(timeout: source["timeout"], retries: source["retries"],
                        user_agent: source["user_agent"], respect_robots: source["respect_robots"], logger: logger)
      }
      ImageDownloader.new(directory: config.resolve(images["directory"]), field: images["field"],
                          threads: images["threads"], fetcher_factory: factory, logger: logger).call(items)
    end

    def save(items)
      db = config.dig("database")
      DatabaseConnector.open(path: config.resolve(db["path"]), table: db["table"],
                             unique_by: db["unique_by"], logger: logger) do |connector|
        [connector.save(items), connector.count]
      end
    end

    def export(items, formats)
      directory = config.resolve(config.dig("output", "directory"))
      name = config.dig("output", "file_name")
      (formats || config.formats).map do |format|
        path = File.join(directory, "#{name}.#{format.to_s.downcase}")
        Exporters.build(format, path: path, logger: logger).export(items)
      end
    end
  end
end
