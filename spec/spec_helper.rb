# frozen_string_literal: true

require_relative "../lib/web_data_collector"
require "tmpdir"
require "stringio"

Dir[File.join(__dir__, "support", "**", "*.rb")].sort.each { |file| require file }

RSpec.configure do |config|
  config.expect_with(:rspec) { |c| c.syntax = :expect }
  config.disable_monkey_patching!
  config.order = :random
  Kernel.srand config.seed
  config.include SpecHelpers
end
