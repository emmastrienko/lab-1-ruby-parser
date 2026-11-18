# frozen_string_literal: true

require "sqlite3"

module WebDataCollector
  # SQLite storage for items.
  #
  # Table layout: service columns (id, scraped_at, created_at, updated_at),
  # a UNIQUE key column (url by default) and one column per item field.
  # Missing columns are added automatically with ALTER TABLE, so the same
  # connector serves both the YAML engine and any DSL pipeline.
  #
  # Duplicates: a re-run finds the row by the unique key and UPDATEs it instead
  # of inserting a copy. All values go through parameterized queries (?); only
  # identifiers (table/column names) are interpolated, and those are validated
  # against a strict whitelist pattern first.
  class DatabaseConnector
    IDENTIFIER = /\A[A-Za-z_][A-Za-z0-9_]*\z/
    SERVICE_COLUMNS = %w[id scraped_at created_at updated_at].freeze

    attr_reader :path, :table, :unique_by

    def self.open(**options)
      connector = new(**options).connect
      return connector unless block_given?

      begin
        yield connector
      ensure
        connector.close
      end
    end

    def initialize(path:, table: "items", unique_by: :url, logger: Logger.new(nil))
      @path = path.to_s
      @table = table.to_s
      @unique_by = unique_by.to_s
      @logger = logger

      problems = []
      problems << "database path must not be empty" if @path.strip.empty?
      problems << "table name #{@table.inspect} is not a valid SQL identifier" unless IDENTIFIER.match?(@table)
      unless IDENTIFIER.match?(@unique_by) && !SERVICE_COLUMNS.include?(@unique_by)
        problems << "unique key #{@unique_by.inspect} is not a valid column name"
      end
      raise ConfigurationError.new(problems, "Invalid database configuration") if problems.any?
    end

    def connect
      return self if connected?

      FileUtils.mkdir_p(File.dirname(path)) unless path == ":memory:"
      @db = SQLite3::Database.new(path)
      @db.results_as_hash = true
      @db.busy_timeout = 5_000
      create_table!
      @logger.debug("Connected to SQLite #{path}, table #{table}")
      self
    rescue SQLite3::Exception, SystemCallError => e
      close
      raise StorageError, "cannot open SQLite database '#{path}': #{e.message}"
    end

    def connected? = !@db.nil? && !@db.closed?

    def close
      @db.close if connected?
      @db = nil
    end

    # Inserts new items and updates existing ones (matched by the unique key)
    # inside one transaction. Returns { inserted:, updated:, skipped: }.
    def save(items)
      collection = ItemCollection.wrap(items)
      result = { inserted: 0, updated: 0, skipped: 0 }
      return result if collection.empty?

      columns = data_columns(collection)
      ensure_columns!(columns)
      now = Time.now.utc.iso8601

      db.transaction do
        collection.each do |item|
          key = item[unique_by]
          if WebDataCollector.blank?(key)
            result[:skipped] += 1
            @logger.warn("Item without '#{unique_by}' not saved: #{item}")
            next
          end

          item_columns = columns.select { |c| item.key?(c) }
          existing = db.execute("SELECT id FROM #{q(table)} WHERE #{q(unique_by)} = ? LIMIT 1",
                                [serialize(key)]).first
          if existing
            update_row(existing["id"], item, item_columns - [unique_by], now)
            result[:updated] += 1
          else
            insert_row(item, item_columns, now)
            result[:inserted] += 1
          end
        end
      end

      @logger.info("SQLite #{table}: #{result[:inserted]} inserted, #{result[:updated]} updated, " \
                   "#{result[:skipped]} skipped")
      result
    rescue SQLite3::Exception => e
      raise StorageError, "failed to save items into '#{table}' (#{path}): #{e.message}"
    end

    def all(limit: nil)
      sql = "SELECT * FROM #{q(table)} ORDER BY id"
      binds = []
      if limit
        sql = "#{sql} LIMIT ?"
        binds << Integer(limit)
      end
      ItemCollection.new(db.execute(sql, binds).map { |row| row_to_item(row) })
    rescue SQLite3::Exception => e
      raise StorageError, "failed to read from '#{table}': #{e.message}"
    end

    def find(key)
      row = db.execute("SELECT * FROM #{q(table)} WHERE #{q(unique_by)} = ? LIMIT 1", [serialize(key)]).first
      row && row_to_item(row)
    rescue SQLite3::Exception => e
      raise StorageError, "failed to read from '#{table}': #{e.message}"
    end

    def count
      db.execute("SELECT COUNT(*) AS n FROM #{q(table)}").first["n"]
    rescue SQLite3::Exception => e
      raise StorageError, "failed to count rows in '#{table}': #{e.message}"
    end

    def columns = db.execute("PRAGMA table_info(#{q(table)})").map { |row| row["name"] }

    private

    def db
      @db || raise(StorageError, "database is not connected; call #connect first")
    end

    def q(identifier) = %("#{identifier}")

    def create_table!
      db.execute(<<~SQL)
        CREATE TABLE IF NOT EXISTS #{q(table)} (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          #{q(unique_by)} TEXT NOT NULL,
          scraped_at TEXT,
          created_at TEXT NOT NULL,
          updated_at TEXT NOT NULL
        )
      SQL
      ensure_columns!([unique_by])
      db.execute("CREATE UNIQUE INDEX IF NOT EXISTS #{q("idx_#{table}_#{unique_by}")} " \
                 "ON #{q(table)} (#{q(unique_by)})")
    end

    def data_columns(collection)
      names = collection.fields.map(&:to_s) - SERVICE_COLUMNS
      invalid = names.reject { |n| IDENTIFIER.match?(n) }
      raise StorageError, "invalid column name(s): #{invalid.join(', ')}" if invalid.any?

      names
    end

    # Columns are declared without a type, so SQLite keeps values as given (TEXT/INTEGER/REAL).
    def ensure_columns!(names)
      missing = names - columns
      missing.each do |name|
        db.execute("ALTER TABLE #{q(table)} ADD COLUMN #{q(name)}")
        @logger.debug("Added column #{name} to #{table}")
      end
    end

    def insert_row(item, item_columns, now)
      names = item_columns + %w[scraped_at created_at updated_at]
      values = item_columns.map { |c| serialize(item[c]) } + [serialize(item.scraped_at), now, now]
      placeholders = Array.new(names.size, "?").join(", ")
      db.execute("INSERT INTO #{q(table)} (#{names.map { |n| q(n) }.join(', ')}) VALUES (#{placeholders})", values)
    end

    def update_row(id, item, item_columns, now)
      assignments = item_columns.map { |c| "#{q(c)} = ?" } + ["scraped_at = ?", "updated_at = ?"]
      values = item_columns.map { |c| serialize(item[c]) } + [serialize(item.scraped_at), now, id]
      db.execute("UPDATE #{q(table)} SET #{assignments.join(', ')} WHERE id = ?", values)
    end

    def serialize(value)
      case value
      when nil, Integer, Float, String then value
      when true then 1
      when false then 0
      when Time then value.utc.iso8601
      when Array, Hash then JSON.generate(value)
      else value.to_s
      end
    end

    def deserialize(value)
      return value unless value.is_a?(String) && value.start_with?("[", "{")

      JSON.parse(value)
    rescue JSON::ParserError
      value
    end

    def row_to_item(row)
      attributes = row.each_with_object({}) do |(key, value), acc|
        next unless key.is_a?(String)
        next if SERVICE_COLUMNS.include?(key)

        acc[key.to_sym] = deserialize(value)
      end
      Item.new(attributes, scraped_at: Item.parse_time(row["scraped_at"]))
    end
  end
end
