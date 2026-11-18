# frozen_string_literal: true

require_relative "exporters/base_exporter"
require_relative "exporters/json_exporter"
require_relative "exporters/csv_exporter"
require_relative "exporters/yaml_exporter"

module WebDataCollector
  # Registry of export formats: Exporters.build(:csv, path: "output/x.csv").export(items)
  module Exporters
    REGISTRY = {
      json: JsonExporter,
      csv: CsvExporter,
      yaml: YamlExporter,
      yml: YamlExporter
    }.freeze

    module_function

    def supported_formats = REGISTRY.keys

    def supported?(format)
      (format.is_a?(Symbol) || format.is_a?(String)) && REGISTRY.key?(format.to_s.downcase.to_sym)
    end

    def exporter_class(format)
      unless supported?(format)
        raise ConfigurationError.new("unsupported export format #{format.inspect} " \
                                     "(supported: #{supported_formats.join(', ')})", "Invalid export")
      end

      REGISTRY.fetch(format.to_s.downcase.to_sym)
    end

    def build(format, path:, logger: Logger.new(nil))
      exporter_class(format).new(path: path, logger: logger)
    end
  end
end
