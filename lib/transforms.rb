# frozen_string_literal: true

module WebDataCollector
  # Named value normalizers usable from YAML (`transform: price`) and from the
  # DSL (`transform: :price`). A DSL field may also pass a Ruby block.
  module Transforms
    RATING_WORDS = {
      "zero" => 0, "one" => 1, "two" => 2, "three" => 3, "four" => 4, "five" => 5
    }.freeze

    BUILT_IN = {
      strip: ->(value, _ctx) { value&.to_s&.strip },
      squish: ->(value, _ctx) { value&.to_s&.gsub(/[[:space:]]+/, " ")&.strip },
      downcase: ->(value, _ctx) { value&.to_s&.downcase },
      upcase: ->(value, _ctx) { value&.to_s&.upcase },
      integer: ->(value, _ctx) { value.is_a?(Integer) ? value : value.to_s[/-?\d+/]&.to_i },
      float: ->(value, _ctx) { Transforms.parse_number(value) },
      price: ->(value, _ctx) { Transforms.parse_number(value) },
      star_rating: ->(value, _ctx) { Transforms.parse_rating(value) },
      absolute_url: ->(value, ctx) { Transforms.absolutize(value, ctx[:page_url]) },
      presence: ->(value, _ctx) { WebDataCollector.blank?(value) ? nil : value }
    }.freeze

    module_function

    def names = BUILT_IN.keys

    def known?(name)
      (name.is_a?(Symbol) || name.is_a?(String)) && BUILT_IN.key?(name.to_sym)
    end

    # Applies one transform (Symbol/String name or Proc) to a value.
    # Procs may take (value) or (value, context); context has :page_url.
    def apply(transform, value, context = {})
      case transform
      when Proc
        transform.parameters.size >= 2 ? transform.call(value, context) : transform.call(value)
      when Symbol, String
        fn = BUILT_IN.fetch(transform.to_sym) do
          raise ArgumentError, "unknown transform '#{transform}' (available: #{names.join(', ')})"
        end
        fn.call(value, context)
      else
        raise ArgumentError, "transform must be a name or a block, got #{transform.class}"
      end
    end

    # "£51.77" -> 51.77, "1,234.50 UAH" -> 1234.5, "n/a" -> nil
    def parse_number(value)
      return value.to_f if value.is_a?(Numeric)

      match = value.to_s.match(/-?\d[\d[:space:],]*(?:\.\d+)?/)
      match && match[0].gsub(/[[:space:],]/, "").to_f
    end

    # "star-rating Three" -> 3, "4 stars" -> 4
    def parse_rating(value)
      words = value.to_s.downcase.split(/[\s_-]+/)
      word = words.find { |w| RATING_WORDS.key?(w) }
      word ? RATING_WORDS[word] : value.to_s[/\d+/]&.to_i
    end

    def absolutize(value, base)
      return nil if WebDataCollector.blank?(value)
      return value.to_s.strip if base.nil?

      URI.join(base, value.to_s.strip).to_s
    rescue URI::Error
      value.to_s.strip
    end
  end
end
