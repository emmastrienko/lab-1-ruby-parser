# frozen_string_literal: true

require "logger"
require "fileutils"
require "json"
require "yaml"
require "time"
require "uri"
require "set"

# Root namespace of the application.
module WebDataCollector
  VERSION = "1.0.0"
  ROOT = File.expand_path("..", __dir__)

  module_function

  def root = ROOT

  # Relative paths from configs/DSL are resolved against the project root,
  # so the app behaves the same no matter which directory it is started from.
  def resolve_path(path, base = ROOT) = File.expand_path(path.to_s, base)

  def blank?(value)
    case value
    when nil then true
    when String then value.strip.empty?
    when Array, Hash then value.empty?
    else false
    end
  end

  # Entry point of the DSL when used explicitly: WebDataCollector.pipeline "X" do ... end
  def pipeline(name, &block) = DSL.define(name, &block)
end

require_relative "errors"
require_relative "url_validator"
require_relative "transforms"
require_relative "item"
require_relative "item_collection"
require_relative "field_definition"
require_relative "filter"
require_relative "item_processor"
require_relative "http_fetcher"
require_relative "simple_website_parser"
require_relative "database_connector"
require_relative "exporters"
require_relative "configurator"
require_relative "app_logger"
require_relative "image_downloader"
require_relative "engine"
require_relative "dsl/pipeline"
require_relative "dsl/pipeline_builder"
require_relative "dsl/pipeline_runner"
require_relative "dsl/dsl"
