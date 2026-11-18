# frozen_string_literal: true

module WebDataCollector
  # Downloads listing pages, finds item elements by CSS selector, extracts
  # fields and returns an ItemCollection. Follows pagination ("next" link)
  # up to max_pages, with a polite delay between requests.
  #
  # Error policy:
  #   * first page cannot be fetched / has no items  -> NetworkError / ParseError
  #   * a later page fails                           -> warning, partial result is kept
  #   * an element misses a required field           -> element skipped with a warning
  class SimpleWebsiteParser
    attr_reader :url, :item_selector, :fields, :next_page_selector, :max_pages, :delay, :stats

    def initialize(url:, item_selector:, fields:, next_page_selector: nil, max_pages: 1, delay: 0,
                   fetcher: nil, logger: Logger.new(nil), timeout: 15, retries: 2,
                   user_agent: nil, respect_robots: true)
      @url = url
      @item_selector = item_selector
      @fields = Array(fields).map { |f| f.is_a?(FieldDefinition) ? f : FieldDefinition.from_h(f) }
      @next_page_selector = WebDataCollector.blank?(next_page_selector) ? nil : next_page_selector
      @max_pages = max_pages
      @delay = delay.to_f
      @logger = logger
      @fetcher = fetcher || HttpFetcher.new(timeout: timeout, retries: retries, user_agent: user_agent,
                                            respect_robots: respect_robots, logger: logger)
      validate!
      reset_stats
    end

    def parse
      reset_stats
      collection = ItemCollection.new
      visited = Set.new
      page_url = url

      while page_url && @stats[:pages] < max_pages
        if visited.include?(page_url)
          @logger.warn("Pagination loop detected at #{page_url}; stopping")
          break
        end
        visited << page_url

        begin
          @logger.info("Fetching page #{@stats[:pages] + 1}: #{page_url}")
          response = @fetcher.fetch(page_url)
          @stats[:pages] += 1
          document = build_document(response)
          page_items = extract_items(document, response.url)
          collection.concat(page_items)
          @logger.info("Page #{@stats[:pages]}: #{page_items.size} item(s) extracted")
          page_url = next_page_url(document, response.url)
        rescue NetworkError, ParseError => e
          raise if collection.empty?

          @stats[:errors] << e.message
          @logger.error("Pagination stopped at #{page_url}: #{e.message}. " \
                        "Keeping #{collection.size} item(s) collected so far.")
          break
        end

        sleep(delay) if page_url && delay.positive? && @stats[:pages] < max_pages
      end

      @stats[:items] = collection.size
      collection
    end

    # Parses an already downloaded HTML string (no network). Useful for tests and debugging.
    def parse_html(html, page_url = url)
      extract_items(build_document(Response.new(html, page_url, nil)), page_url)
    end

    private

    def reset_stats
      @stats = { pages: 0, items: 0, skipped: 0, errors: [] }
    end

    def validate!
      problems = []
      unless UrlValidator.valid?(url)
        problems << "source URL #{url.inspect} is not a valid http(s) URL"
      end
      if WebDataCollector.blank?(item_selector)
        problems << "item selector must not be empty"
      elsif (error = FieldDefinition.selector_error(item_selector))
        problems << "invalid item selector #{item_selector.inspect} (#{error})"
      end
      if next_page_selector && (error = FieldDefinition.selector_error(next_page_selector))
        problems << "invalid next page selector #{next_page_selector.inspect} (#{error})"
      end
      problems << "at least one field must be defined" if fields.empty?
      fields.each { |field| problems.concat(field.problems) }
      duplicates = fields.map(&:name).tally.select { |_, n| n > 1 }.keys
      problems << "duplicate field name(s): #{duplicates.join(', ')}" if duplicates.any?
      problems << "max_pages must be a positive integer" unless max_pages.is_a?(Integer) && max_pages.positive?
      problems << "delay must not be negative" if delay.negative?
      raise ConfigurationError.new(problems, "Invalid parser configuration") if problems.any?
    end

    def build_document(response)
      body = response.body.to_s
      raise ParseError, "empty response body from #{response.url}" if body.strip.empty?

      Nokogiri::HTML(body, response.url, response.encoding)
    rescue Nokogiri::SyntaxError => e
      raise ParseError, "cannot parse HTML from #{response.url}: #{e.message}"
    end

    def extract_items(document, page_url)
      nodes = document.css(item_selector)
      if nodes.empty?
        raise ParseError, "no elements match item selector '#{item_selector}' on #{page_url} " \
                          "— the page structure may have changed"
      end

      context = { page_url: page_url }
      page_values = fields.select(&:page_scope?).to_h { |f| [f.name, f.extract(document, context)] }

      items = ItemCollection.new
      nodes.each_with_index do |node, index|
        item = build_item(node, index, context, page_values)
        item ? items << item : @stats[:skipped] += 1
      end
      @logger.warn("All #{nodes.size} element(s) on #{page_url} were skipped") if items.empty?
      items
    end

    def build_item(node, index, context, page_values)
      attributes = fields.to_h do |field|
        [field.name, field.page_scope? ? page_values[field.name] : field.extract(node, context)]
      end
      missing = fields.select { |f| f.required? && WebDataCollector.blank?(attributes[f.name]) }
      if missing.any?
        @logger.warn("Skipping element ##{index + 1} on #{context[:page_url]}: " \
                     "required field(s) #{missing.map(&:name).join(', ')} not found")
        return nil
      end

      Item.new(attributes)
    rescue StandardError => e
      @logger.warn("Skipping element ##{index + 1} on #{context[:page_url]}: #{e.class}: #{e.message}")
      nil
    end

    def next_page_url(document, page_url)
      return nil unless next_page_selector

      link = document.at_css(next_page_selector)
      return nil unless link

      href = link.name == "a" ? link["href"] : link.at_css("a")&.[]("href")
      return nil if WebDataCollector.blank?(href)

      URI.join(page_url, href.strip).to_s
    rescue URI::Error => e
      @logger.warn("Invalid next page link on #{page_url}: #{e.message}")
      nil
    end
  end
end
