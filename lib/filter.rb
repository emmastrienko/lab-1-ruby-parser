# frozen_string_literal: true

module WebDataCollector
  # A predicate that decides whether an Item is kept.
  #
  # * Field filter  — `Filter.new(field: :price) { |value| value > 0 }`: the block
  #   receives the value of that field.
  # * Record filter — `Filter.new { |item| item.rating >= 3 }`: the block receives the Item.
  # * Condition     — `Filter.condition(:price, :gt, 10)` (used by YAML and DSL shorthand).
  #
  # An item passes when the block returns a truthy value. Several filters are
  # combined with logical AND, in the order they were declared.
  class Filter
    OPERATORS = {
      eq: ->(v, e) { v == e || v.to_s == e.to_s },
      neq: ->(v, e) { !(v == e || v.to_s == e.to_s) },
      gt: ->(v, e) { Filter.compare(v, e) { |a, b| a > b } },
      gte: ->(v, e) { Filter.compare(v, e) { |a, b| a >= b } },
      lt: ->(v, e) { Filter.compare(v, e) { |a, b| a < b } },
      lte: ->(v, e) { Filter.compare(v, e) { |a, b| a <= b } },
      contains: ->(v, e) { v.is_a?(Array) ? v.include?(e) : v.to_s.downcase.include?(e.to_s.downcase) },
      matches: ->(v, e) { e.match?(v.to_s) },
      in: ->(v, e) { Array(e).map(&:to_s).include?(v.to_s) },
      present: ->(v, _e) { !WebDataCollector.blank?(v) }
    }.freeze

    attr_reader :field, :description

    def initialize(field: nil, description: nil, negate: false, &predicate)
      raise ArgumentError, "a filter needs a block" unless predicate

      @field = field&.to_sym
      @predicate = predicate
      @negate = negate
      @description = description || (field ? "custom filter on :#{field}" : "custom record filter")
    end

    # The same predicate with the result inverted (used by DSL `reject`).
    def negated
      Filter.new(field: field, description: "not (#{description})", negate: !@negate, &@predicate)
    end

    def self.operators = OPERATORS.keys

    def self.condition(field, operator, expected = nil)
      op = operator.to_s.to_sym
      fn = OPERATORS.fetch(op) do
        raise ConfigurationError, "unknown filter operator '#{operator}' (supported: #{operators.join(', ')})"
      end
      if op == :matches
        expected = begin
          Regexp.new(expected.is_a?(Regexp) ? expected.source : expected.to_s, Regexp::IGNORECASE)
        rescue RegexpError => e
          raise ConfigurationError, "invalid regular expression for filter on '#{field}': #{e.message}"
        end
      end
      new(field: field, description: "#{field} #{op} #{expected.inspect}") { |value| fn.call(value, expected) }
    end

    # YAML form: { field: price, op: gt, value: 0 }
    def self.from_h(hash)
      raise ConfigurationError, "filter must be a mapping, got #{hash.inspect}" unless hash.is_a?(Hash)

      h = hash.transform_keys(&:to_sym)
      raise ConfigurationError, "filter #{hash.inspect} has no 'field'" if WebDataCollector.blank?(h[:field])

      condition(h[:field], h.fetch(:op, :present), h[:value])
    end

    def self.compare(value, expected)
      a = value.is_a?(Numeric) ? value : Transforms.parse_number(value)
      b = expected.is_a?(Numeric) ? expected : Transforms.parse_number(expected)
      return false if a.nil? || b.nil?

      yield a, b
    end

    def call(item)
      result = field ? @predicate.call(item[field]) : @predicate.call(item)
      @negate ? !result : (result ? true : false)
    end

    def to_proc = method(:call).to_proc
    def to_s = description
  end
end
