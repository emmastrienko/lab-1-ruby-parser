# frozen_string_literal: true

module WebDataCollector
  module Exporters
    class JsonExporter < BaseExporter
      EXTENSIONS = %w[json].freeze

      def render(collection) = "#{JSON.pretty_generate(collection.to_hashes)}\n"
    end
  end
end
