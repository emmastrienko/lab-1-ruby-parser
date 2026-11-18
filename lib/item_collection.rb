# frozen_string_literal: true

module WebDataCollector
  # An ordered set of Item objects with querying helpers.
  # Includes Enumerable, so map/count/min_by/group_by/etc. work out of the box;
  # select/reject/where return a new ItemCollection instead of a plain Array.
  class ItemCollection
    include Enumerable

    def self.wrap(items) = items.is_a?(ItemCollection) ? items : new(items)

    def initialize(items = [])
      @items = []
      concat(items || [])
    end

    def add(item)
      unless item.is_a?(Item)
        raise ArgumentError, "ItemCollection accepts only #{Item} objects, got #{item.class}"
      end

      @items << item
      self
    end
    alias << add

    def concat(items)
      items.each { |item| add(item) }
      self
    end

    # Removes all items equal to the given one; returns true if anything was removed.
    def remove(item) = !@items.delete(item).nil?

    def remove_if(&block)
      @items.reject!(&block)
      self
    end

    def clear
      @items.clear
      self
    end

    def each(&block)
      return enum_for(:each) { size } unless block

      @items.each(&block)
      self
    end

    def size = @items.size
    alias length size

    def empty? = @items.empty?
    def [](index) = @items[index]
    def last(count = nil) = count ? @items.last(count) : @items.last

    def select(&block)
      return enum_for(:select) unless block

      self.class.new(@items.select(&block))
    end
    alias filter select

    def reject(&block)
      return enum_for(:reject) unless block

      self.class.new(@items.reject(&block))
    end

    # where(price: 10..50, title: /ruby/i, rating: [4, 5], in_stock: true)
    def where(**conditions)
      select { |item| conditions.all? { |field, expected| matches?(item[field], expected) } }
    end

    def find_by(**conditions)
      find { |item| conditions.all? { |field, expected| matches?(item[field], expected) } }
    end

    # Sorts by a field; items where the field is nil always go last.
    def sort_by_field(field, order = :asc)
      order = order.to_sym
      raise ArgumentError, "sort order must be :asc or :desc, got #{order.inspect}" unless %i[asc desc].include?(order)

      present, missing = @items.partition { |item| !item[field].nil? }
      sorted = present.sort_by { |item| sort_key(item[field]) }
      sorted.reverse! if order == :desc
      self.class.new(sorted + missing)
    end

    # Keeps the first item for every value of the field. Items without a value are kept.
    def uniq_by(field)
      self.class.new(@items.uniq { |item| item[field].nil? ? item.object_id : item[field] })
    end

    def pluck(field) = @items.map { |item| item[field] }

    # Union of fields of all items, in first-seen order.
    def fields = @items.flat_map(&:fields).uniq

    def to_a = @items.dup

    # Export-ready representation: array of plain hashes.
    def to_hashes = @items.map(&:to_h)

    def to_json(*args) = to_hashes.to_json(*args)

    def ==(other) = other.is_a?(ItemCollection) && other.to_a == @items

    def to_s = "#<ItemCollection size=#{size}>"

    def inspect
      preview = @items.first(3).map(&:inspect).join(", ")
      "#<ItemCollection size=#{size} [#{preview}#{', ...' if size > 3}]>"
    end

    private

    def matches?(value, expected)
      case expected
      when Proc then expected.call(value)
      when Regexp then expected.match?(value.to_s)
      when Range then !value.nil? && expected.cover?(value)
      when Array then expected.include?(value)
      else value == expected
      end
    rescue ArgumentError, TypeError
      false
    end

    # Numbers sort before strings so mixed columns never raise.
    def sort_key(value)
      value.is_a?(Numeric) ? [0, value] : [1, value.to_s.downcase]
    end
  end
end
