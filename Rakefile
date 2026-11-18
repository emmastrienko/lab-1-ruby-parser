# frozen_string_literal: true

require "rake/clean"

begin
  require "rspec/core/rake_task"
  RSpec::Core::RakeTask.new(:spec)
rescue LoadError
  desc "Run tests (rspec is not installed — run `bundle install`)"
  task(:spec) { abort "rspec is not installed — run `bundle install`" }
end

task default: :spec

desc "Collect data using config/settings.yml"
task :run do
  ruby "main.rb"
end

desc "Run a DSL pipeline: rake \"pipeline[dsl/books_pipeline.rb]\""
task :pipeline, [:file] do |_t, args|
  ruby "main.rb", "--pipeline", args[:file] || "dsl/books_pipeline.rb"
end

namespace :db do
  desc "Show records saved in SQLite: rake \"db:show[20]\""
  task :show, [:limit] do |_t, args|
    ruby "main.rb", "--show", (args[:limit] || 10).to_s
  end

  desc "Delete the SQLite database"
  task :reset do
    rm_f Dir["data/*.sqlite3"]
  end
end

CLEAN.include("output/*", "logs/*")
