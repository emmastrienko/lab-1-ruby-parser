# frozen_string_literal: true

require "csv"

module WebDataCollector
  module Exporters
    class CsvExporter < BaseExporter
      EXTENSIONS = %w[csv].freeze
      BOM = "﻿" # lets Excel detect UTF-8 (Cyrillic, "£", etc.)

      def render(collection)
        headers = collection.fields.map(&:to_s) + ["scraped_at"]
        body = CSV.generate do |csv|
          csv << headers
          collection.each do |item|
            row = item.to_h
            csv << headers.map { |h| cell(row[h.to_sym]) }
          end
        end
        BOM + body
      end

      private

      def cell(value)
        case value
        when Array then value.join("; ")
        when Hash then JSON.generate(value)
        else value
        end
      end
    end
  end
end
