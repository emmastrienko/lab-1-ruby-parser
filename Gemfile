# frozen_string_literal: true

source "https://rubygems.org"

ruby ">= 3.1"

gem "mechanize", "~> 2.10"   # HTTP client: cookies, redirects, robots.txt, timeouts
gem "nokogiri", "~> 1.16"    # HTML parsing + CSS selectors
gem "sqlite3", "~> 2.0"      # SQLite storage

# Since Ruby 3.4/3.5 these are bundled (not default) gems and must be declared explicitly.
gem "csv"
gem "logger"

gem "rake"

group :test do
  gem "rspec", "~> 3.13"
end
