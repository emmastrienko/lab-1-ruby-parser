# frozen_string_literal: true

module WebDataCollector
  # One record extracted from a web page.
  #
  # The attribute set is dynamic — it is defined by the parser configuration
  # (YAML fields or DSL `field` declarations), so the same model works for
  # books, products, articles, etc. Values are reachable as item[:price],
  # item["price"] or item.price.
  class Item
    attr_reader :scraped_at

    # Item.new({ title: "X" }) and Item.new(title: "X") are both supported.
    def initialize(attributes = {}, scraped_at: Time.now, **keyword_attributes)
      unless attributes.is_a?(Hash)
        raise ArgumentError, "Item attributes must be a Hash, got #{attributes.class}"
      end

      @attributes = {}
      attributes.merge(keyword_attributes).each { |key, value| self[key] = value }
      @scraped_at = scraped_at
    end

    # Rebuilds an item from #to_h output (export files, database rows).
    def self.from_h(hash)
      data = hash.to_h.transform_keys(&:to_sym)
      new(data, scraped_at: parse_time(data.delete(:scraped_at)))
    end

    def self.parse_time(value)
      case value
      when Time then value
      when nil, "" then nil
      else Time.parse(value.to_s)
      end
    rescue ArgumentError
      nil
    end

    def attributes = @attributes.dup
    def fields = @attributes.keys
    def [](key) = @attributes[normalize_key(key)]
    def key?(key) = @attributes.key?(normalize_key(key))

    def []=(key, value)
      @attributes[normalize_key(key)] = value
    end

    def fetch(key, *default, &block) = @attributes.fetch(normalize_key(key), *default, &block)

    # Export-ready representation.
    def to_h = @attributes.merge(scraped_at: scraped_at&.iso8601)

    def ==(other) = other.is_a?(Item) && other.attributes == @attributes
    alias eql? ==

    def hash = [self.class, @attributes].hash

    def to_s
      "#<Item #{@attributes.map { |k, v| "#{k}=#{v.inspect}" }.join(', ')}>"
    end
    alias inspect to_s

    def method_missing(name, *args)
      key = name.to_s
      if key.end_with?("=") && args.size == 1
        self[key.chomp("=")] = args.first
      elsif args.empty? && @attributes.key?(name)
        @attributes[name]
      else
        super
      end
    end

    def respond_to_missing?(name, include_private = false)
      @attributes.key?(name.to_s.chomp("=").to_sym) || super
    end

    private

    def normalize_key(key)
      unless key.is_a?(Symbol) || key.is_a?(String)
        raise ArgumentError, "attribute name must be a Symbol or String, got #{key.class}"
      end

      key.to_sym
    end
  end
end
