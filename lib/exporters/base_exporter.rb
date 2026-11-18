# frozen_string_literal: true

module WebDataCollector
  module Exporters
    # Common part of all exporters: path validation, directory creation, error handling.
    # Subclasses define EXTENSIONS and #render(collection) -> String.
    class BaseExporter
      FORBIDDEN_CHARS = /[<>:"|?*\x00-\x1f]/

      attr_reader :path

      def self.format_name = name.split("::").last.sub("Exporter", "").upcase
      def self.extensions = self::EXTENSIONS

      def self.path_problems(path)
        p = path.to_s
        return ["export path must not be empty"] if p.strip.empty?

        problems = []
        if p.end_with?("/", "\\") || File.directory?(p)
          problems << "export path #{p.inspect} is a directory; a file name is required"
        elsif File.basename(p).match?(FORBIDDEN_CHARS)
          problems << "export file name #{File.basename(p).inspect} contains forbidden characters"
        elsif !extensions.include?(File.extname(p).delete(".").downcase)
          problems << "export path #{p.inspect} must end with " \
                      "#{extensions.map { |e| ".#{e}" }.join(' or ')} for #{format_name} format"
        end
        problems
      end

      def initialize(path:, logger: Logger.new(nil))
        @path = path.to_s
        @logger = logger
        problems = self.class.path_problems(@path)
        raise ConfigurationError.new(problems, "Invalid export path") if problems.any?
      end

      def export(items)
        collection = ItemCollection.wrap(items)
        FileUtils.mkdir_p(File.dirname(path))
        File.write(path, render(collection), encoding: "UTF-8")
        @logger.info("Exported #{collection.size} item(s) to #{path} (#{self.class.format_name})")
        path
      rescue SystemCallError, IOError => e
        raise ExportError, "cannot write #{self.class.format_name} file '#{path}': #{e.message}"
      end

      def render(_collection) = raise(NotImplementedError)
    end
  end
end
