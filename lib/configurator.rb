# frozen_string_literal: true

module WebDataCollector
  # Loads, merges and validates application settings.
  #
  # Priority (lowest -> highest):
  #   DEFAULTS < config/settings.yml < config/settings.local.yml < overrides: < ENV
  #
  # settings.local.yml is git-ignored — the place for anything machine-specific
  # or sensitive. Environment variables are listed in ENV_OVERRIDES.
  class Configurator
    DEFAULT_PATH = File.join(ROOT, "config", "settings.yml")
    LOG_LEVELS = %w[debug info warn error fatal].freeze

    REQUIRED_KEYS = [
      %w[source url], %w[parser item_selector], %w[parser fields],
      %w[database path], %w[database table], %w[output directory]
    ].freeze

    ENV_OVERRIDES = {
      "WDC_SOURCE_URL" => %w[source url],
      "WDC_MAX_PAGES" => %w[source max_pages],
      "WDC_DATABASE_PATH" => %w[database path],
      "WDC_LOG_LEVEL" => %w[application log_level]
    }.freeze

    DEFAULTS = {
      "application" => { "name" => "web_data_collector", "log_level" => "info",
                         "log_file" => "logs/app.log", "log_to_stdout" => true },
      "source" => { "timeout" => 15, "retries" => 2, "max_pages" => 1, "delay" => 1.0,
                    "respect_robots" => true, "user_agent" => nil },
      "parser" => { "next_page_selector" => nil, "fields" => [] },
      "processing" => { "unique_by" => "url", "filters" => [], "sort_by" => nil,
                        "sort_order" => "asc", "limit" => nil },
      "database" => { "adapter" => "sqlite", "table" => "items", "unique_by" => "url" },
      "output" => { "directory" => "output", "file_name" => "items", "formats" => ["json"] },
      "images" => { "enabled" => false, "field" => "image_url", "directory" => "output/images",
                    "threads" => 4 }
    }.freeze

    attr_reader :path, :settings

    def self.load(path = DEFAULT_PATH, env: ENV, overrides: {}) = new(path, env: env, overrides: overrides)

    def initialize(path = DEFAULT_PATH, env: ENV, overrides: {})
      @path = File.expand_path(path)
      raw = read_yaml(@path)
      local = @path.sub(/\.ya?ml\z/, ".local.yml")
      raw = deep_merge(raw, read_yaml(local)) if local != @path && File.file?(local)
      raw = deep_merge(raw, stringify_keys(overrides))

      @settings = deep_merge(Marshal.load(Marshal.dump(DEFAULTS)), raw)
      normalize_output!(raw)
      apply_env!(env)
      validate!
    end

    def dig(*keys) = settings.dig(*keys.map(&:to_s))
    def resolve(path) = WebDataCollector.resolve_path(path)

    def field_definitions = dig("parser", "fields").map { |f| FieldDefinition.from_h(f) }
    def filters = Array(dig("processing", "filters")).map { |f| Filter.from_h(f) }
    def formats = Array(dig("output", "formats")).map { |f| f.to_s.downcase.to_sym }

    def to_h = Marshal.load(Marshal.dump(settings))

    private

    def read_yaml(file)
      raise ConfigurationError, "configuration file not found: #{file}" unless File.file?(file)

      data = YAML.safe_load_file(file, aliases: true) || {}
      raise ConfigurationError, "root of #{file} must be a mapping" unless data.is_a?(Hash)

      data
    rescue Psych::SyntaxError => e
      raise ConfigurationError, "YAML syntax error in #{file}: #{e.message}"
    end

    def deep_merge(base, other)
      base.merge(other) do |_key, a, b|
        if a.is_a?(Hash) && b.is_a?(Hash) then deep_merge(a, b)
        elsif a.is_a?(Hash) && b.nil? then a # an empty section in YAML keeps defaults
        else b
        end
      end
    end

    def stringify_keys(hash)
      hash.to_h { |k, v| [k.to_s, v.is_a?(Hash) ? stringify_keys(v) : v] }
    end

    # Accept the short form from the assignment: `output.format: json`
    def normalize_output!(raw)
      output = raw["output"]
      return unless output.is_a?(Hash) && output.key?("format") && !output.key?("formats")

      settings["output"]["formats"] = Array(output["format"])
    end

    def apply_env!(env)
      ENV_OVERRIDES.each do |var, (section, key)|
        value = env[var]
        next if value.nil? || value.strip.empty?

        settings[section][key] = value.match?(/\A\d+\z/) ? value.to_i : value
      end
    end

    def validate!
      problems = []
      DEFAULTS.each_key do |section|
        problems << "section '#{section}' must be a mapping" unless settings[section].is_a?(Hash)
      end
      raise ConfigurationError.new(problems, "Invalid configuration in #{path}") if problems.any?

      REQUIRED_KEYS.each do |keys|
        problems << "missing required parameter '#{keys.join('.')}'" if WebDataCollector.blank?(dig(*keys))
      end

      url = dig("source", "url")
      if url && !UrlValidator.valid?(url)
        problems << "source.url #{url.inspect} is not a valid http(s) URL"
      end
      check_number(problems, "source.timeout", positive: true)
      check_integer(problems, "source.max_pages", minimum: 1)
      check_integer(problems, "source.retries", minimum: 0)
      check_number(problems, "source.delay", positive: false)

      level = dig("application", "log_level").to_s.downcase
      problems << "application.log_level must be one of: #{LOG_LEVELS.join(', ')}" unless LOG_LEVELS.include?(level)
      problems << "database.adapter must be 'sqlite'" unless dig("database", "adapter").to_s == "sqlite"

      validate_fields(problems)
      validate_filters(problems)
      validate_output(problems)

      order = dig("processing", "sort_order").to_s
      problems << "processing.sort_order must be asc or desc" unless %w[asc desc].include?(order)
      limit = dig("processing", "limit")
      problems << "processing.limit must be a positive integer or null" unless limit.nil? || (limit.is_a?(Integer) && limit.positive?)
      check_integer(problems, "images.threads", minimum: 1)

      raise ConfigurationError.new(problems, "Invalid configuration in #{path}") if problems.any?
    end

    def validate_fields(problems)
      fields = dig("parser", "fields")
      return unless fields
      return problems << "parser.fields must be a list" unless fields.is_a?(Array)

      fields.each do |definition|
        problems.concat(FieldDefinition.from_h(definition).problems)
      rescue ConfigurationError => e
        problems.concat(e.problems)
      end
      selector = dig("parser", "item_selector")
      if selector.is_a?(String) && (error = FieldDefinition.selector_error(selector))
        problems << "parser.item_selector is not a valid CSS selector (#{error})"
      end
    end

    def validate_filters(problems)
      filters = dig("processing", "filters")
      return problems << "processing.filters must be a list" unless filters.nil? || filters.is_a?(Array)

      Array(filters).each do |definition|
        Filter.from_h(definition)
      rescue ConfigurationError => e
        problems.concat(e.problems)
      end
    end

    def validate_output(problems)
      formats = dig("output", "formats")
      return problems << "output.formats must be a list" unless formats.is_a?(Array)

      formats.each do |format|
        unless Exporters.supported?(format)
          problems << "unsupported output format #{format.inspect} (supported: #{Exporters.supported_formats.join(', ')})"
        end
      end
      name = dig("output", "file_name").to_s
      problems << "output.file_name must not be empty or contain path separators" if name.strip.empty? || name.match?(%r{[/\\]})
    end

    def check_number(problems, key, positive:)
      value = dig(*key.split("."))
      ok = value.is_a?(Numeric) && (positive ? value.positive? : value >= 0)
      problems << "#{key} must be a #{positive ? 'positive' : 'non-negative'} number" unless ok
    end

    def check_integer(problems, key, minimum:)
      value = dig(*key.split("."))
      problems << "#{key} must be an integer >= #{minimum}" unless value.is_a?(Integer) && value >= minimum
    end
  end
end
