# frozen_string_literal: true

module WebDataCollector
  module Exporters
    class YamlExporter < BaseExporter
      EXTENSIONS = %w[yml yaml].freeze

      def self.format_name = "YAML"

      def render(collection) = collection.to_hashes.map { |h| h.transform_keys(&:to_s) }.to_yaml
    end
  end
end
