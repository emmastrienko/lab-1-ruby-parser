# frozen_string_literal: true

module WebDataCollector
  module UrlValidator
    module_function

    # Only absolute http(s) URLs with a host are accepted as data sources.
    def valid?(url)
      return false unless url.is_a?(String)

      uri = URI.parse(url.strip)
      uri.is_a?(URI::HTTP) && !uri.host.to_s.empty?
    rescue URI::InvalidURIError
      false
    end
  end
end
