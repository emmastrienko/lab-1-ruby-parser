# frozen_string_literal: true

require "digest"

module WebDataCollector
  # Downloads images referenced by items using a small pool of worker threads.
  #
  # Why threads: downloads are I/O-bound, so Ruby threads overlap network waits
  # even with the GVL. Each worker owns its own fetcher (Mechanize agents are
  # not thread-safe); shared counters are protected by a Mutex; a failed image
  # is logged and counted but never stops the other workers.
  class ImageDownloader
    Result = Struct.new(:downloaded, :cached, :failed, :missing, keyword_init: true)

    def initialize(directory:, field: :image_url, threads: 4, fetcher_factory: nil, logger: Logger.new(nil))
      @directory = directory
      @field = field.to_sym
      @threads = threads
      @logger = logger
      @fetcher_factory = fetcher_factory || -> { HttpFetcher.new(logger: logger) }
    end

    def call(items)
      collection = ItemCollection.wrap(items)
      stats = { downloaded: 0, cached: 0, failed: 0, missing: 0 }
      return Result.new(**stats) if collection.empty?

      FileUtils.mkdir_p(@directory)
      queue = Queue.new
      collection.each { |item| queue << item }
      mutex = Mutex.new

      workers = Array.new([@threads, collection.size].min) do
        Thread.new do
          fetcher = @fetcher_factory.call
          while (item = next_item(queue))
            outcome = download(fetcher, item)
            mutex.synchronize { stats[outcome] += 1 }
          end
        end
      end
      workers.each(&:join)

      @logger.info("Images: #{stats[:downloaded]} downloaded, #{stats[:cached]} already present, " \
                   "#{stats[:failed]} failed, #{stats[:missing]} without URL (#{@threads} threads)")
      Result.new(**stats)
    end

    private

    def next_item(queue)
      queue.pop(true)
    rescue ThreadError
      nil
    end

    def download(fetcher, item)
      url = item[@field]
      return :missing if WebDataCollector.blank?(url)

      path = File.join(@directory, file_name_for(url))
      item[:image_path] = path
      return :cached if File.exist?(path)

      File.binwrite(path, fetcher.fetch(url).body)
      :downloaded
    rescue NetworkError, SystemCallError => e
      item[:image_path] = nil
      @logger.warn("Image #{url} not downloaded: #{e.message}")
      :failed
    end

    def file_name_for(url)
      ext = File.extname(URI.parse(url).path.to_s)
      ext = ".jpg" unless ext.match?(/\A\.(jpe?g|png|gif|webp|svg)\z/i)
      "#{Digest::SHA1.hexdigest(url)}#{ext.downcase}"
    rescue URI::Error
      "#{Digest::SHA1.hexdigest(url)}.jpg"
    end
  end
end
