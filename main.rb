#!/usr/bin/env ruby
# frozen_string_literal: true

# Entry point.
#   ruby main.rb                                  # collect data using config/settings.yml
#   ruby main.rb --format json,csv,yaml           # override export formats
#   ruby main.rb --pipeline dsl/books_pipeline.rb # run a DSL pipeline
#   ruby main.rb --show 10                        # print records stored in SQLite

require "optparse"
require_relative "lib/web_data_collector"

WDC = WebDataCollector

options = { mode: :run, config: WDC::Configurator::DEFAULT_PATH }

cli = OptionParser.new do |o|
  o.banner = "Usage: ruby main.rb [options]"
  o.on("-c", "--config PATH", "YAML configuration file (default: config/settings.yml)") { |v| options[:config] = v }
  o.on("-p", "--pipeline FILE", "Run the pipeline(s) described in a DSL file") do |v|
    options[:mode] = :pipeline
    options[:pipeline] = v
  end
  o.on("-f", "--format LIST", Array, "Export formats for this run, e.g. json,csv,yaml") { |v| options[:formats] = v }
  o.on("-s", "--show [N]", Integer, "Show N records saved in the database (default 10)") do |v|
    options[:mode] = :show
    options[:limit] = v || 10
  end
  o.on("-v", "--version", "Print version") do
    puts "web_data_collector #{WDC::VERSION}"
    exit
  end
  o.on("-h", "--help", "Show this help") do
    puts o
    exit
  end
end

begin
  cli.parse!(ARGV)

  case options[:mode]
  when :run
    summary = WDC::Engine.new(config_path: options[:config]).run(formats: options[:formats])
    puts "\n#{summary}"

  when :pipeline
    config = File.file?(options[:config]) ? WDC::Configurator.load(options[:config]) : nil
    level = ENV.fetch("WDC_LOG_LEVEL", config&.dig("application", "log_level") || "info")
    log_file = WDC.resolve_path(config&.dig("application", "log_file") || "logs/app.log")
    logger = WDC::AppLogger.build(level: level, file: log_file)
    WDC::DSL.load_file(options[:pipeline]).each do |pipeline|
      puts "\n#{WDC::DSL::PipelineRunner.new(pipeline, logger: logger).run}"
    end

  when :show
    config = WDC::Configurator.load(options[:config])
    db = config.dig("database")
    WDC::DatabaseConnector.open(path: config.resolve(db["path"]), table: db["table"],
                                unique_by: db["unique_by"]) do |conn|
      puts "Table '#{db['table']}' contains #{conn.count} record(s); showing up to #{options[:limit]}:"
      conn.all(limit: options[:limit]).each { |item| puts "  #{item}" }
    end
  end
rescue OptionParser::ParseError => e
  warn "#{e.message}\n\n#{cli}"
  exit 2
rescue WDC::ValidationError, WDC::DSL::DSLError => e
  warn "\nConfiguration error — #{e.message}"
  exit 2
rescue WDC::Error => e
  warn "\nError — #{e.message}\nTechnical details are in the log file (logs/app.log)."
  exit 1
rescue Interrupt
  warn "\nInterrupted by user."
  exit 130
end
