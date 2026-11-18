# frozen_string_literal: true

require "nokogiri"

module WebDataCollector
  # Describes how to extract one attribute of an Item from HTML:
  #
  #   name       — attribute name (identifier)
  #   selector   — CSS selector, relative to the item element (or to the whole page for scope: :page)
  #   attribute  — HTML attribute to read; text content is used when omitted
  #   transform  — name(s) of built-in Transforms and/or a block, applied in order
  #   required   — items where the value is blank are skipped
  #   default    — value used when nothing was found
  #   multiple   — collect values of all matching elements into an Array
  #   scope      — :item (default) or :page
  class FieldDefinition
    NAME_PATTERN = /\A[a-z_][a-z0-9_]*\z/i
    SCOPES = %i[item page].freeze
    OPTIONS = %i[name selector attribute transform required default multiple scope].freeze

    attr_reader :name, :selector, :attribute, :transforms, :default, :scope

    def initialize(name:, selector:, attribute: nil, transform: nil, required: false,
                   default: nil, multiple: false, scope: :item, &block)
      @name = name.is_a?(String) || name.is_a?(Symbol) ? name.to_s.strip.to_sym : name
      @selector = selector
      @attribute = attribute&.to_s
      @transforms = (transform.is_a?(Array) ? transform : [transform]).compact
      @transforms << block if block
      @required = required ? true : false
      @default = default
      @multiple = multiple ? true : false
      @scope = scope.respond_to?(:to_sym) ? scope.to_sym : scope
    end

    # Builds a field from a YAML hash (string keys).
    def self.from_h(hash)
      raise ConfigurationError, "field definition must be a mapping, got #{hash.inspect}" unless hash.is_a?(Hash)

      opts = hash.transform_keys(&:to_sym)
      unknown = opts.keys - OPTIONS
      if unknown.any?
        raise ConfigurationError, "unknown option(s) #{unknown.join(', ')} for field '#{opts[:name]}'"
      end

      new(**opts, name: opts[:name], selector: opts[:selector])
    end

    def self.selector_error(selector)
      @probe ||= Nokogiri::HTML("<html><body></body></html>")
      @probe.css(selector)
      nil
    rescue Nokogiri::CSS::SyntaxError, Nokogiri::XML::XPath::SyntaxError => e
      e.message.lines.first.to_s.strip
    end

    def required? = @required
    def multiple? = @multiple
    def page_scope? = scope == :page

    # List of configuration problems (empty when the field is valid).
    def problems
      list = []
      label = "field #{name.inspect}"
      list << "#{label}: name must be an identifier (letters, digits, underscore)" unless valid_name?

      if !selector.is_a?(String) || selector.strip.empty?
        list << "#{label}: CSS selector must be a non-empty string"
      elsif (error = self.class.selector_error(selector))
        list << "#{label}: invalid CSS selector #{selector.inspect} (#{error})"
      end

      list << "#{label}: attribute must not be empty" if attribute && attribute.strip.empty?
      list << "#{label}: scope must be one of #{SCOPES.join(', ')}" unless SCOPES.include?(scope)
      transforms.each do |t|
        next if t.is_a?(Proc) || Transforms.known?(t)

        list << "#{label}: unknown transform #{t.inspect} (available: #{Transforms.names.join(', ')})"
      end
      list
    end

    # Extracts and normalizes the value from a Nokogiri node (item element or document).
    def extract(node, context = {})
      elements = node.css(selector)
      value =
        if elements.empty? then nil
        elsif multiple? then elements.map { |el| transform(raw_value(el), context) }.compact
        else transform(raw_value(elements.first), context)
        end
      WebDataCollector.blank?(value) && !default.nil? ? default : value
    end

    def to_h
      {
        name: name, selector: selector, attribute: attribute,
        transforms: transforms.map { |t| t.is_a?(Proc) ? "<block>" : t.to_sym },
        required: required?, multiple: multiple?, scope: scope, default: default
      }
    end

    private

    def valid_name? = name.is_a?(Symbol) && NAME_PATTERN.match?(name.to_s)

    def raw_value(element)
      raw = attribute ? element[attribute] : element.text
      raw.is_a?(String) ? raw.strip : raw
    end

    def transform(value, context)
      transforms.reduce(value) { |acc, t| Transforms.apply(t, acc, context) }
    end
  end
end
