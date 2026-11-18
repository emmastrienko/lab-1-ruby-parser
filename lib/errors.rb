# frozen_string_literal: true

module WebDataCollector
  # Base class: everything the app raises on purpose inherits from it,
  # so callers can tell expected failures from programming bugs.
  class Error < StandardError; end

  # An error that carries a list of human-readable problems.
  class ValidationError < Error
    attr_reader :problems

    def initialize(problems = [], header = default_header)
      @problems = Array(problems).map(&:to_s)
      message =
        if @problems.size == 1 then "#{header}: #{@problems.first}"
        else "#{header}:\n  - #{@problems.join("\n  - ")}"
        end
      super(message)
    end

    private

    def default_header = "Validation failed"
  end

  class ConfigurationError < ValidationError
    private def default_header = "Invalid configuration"
  end

  class NetworkError < Error; end
  class ParseError < Error; end
  class StorageError < Error; end
  class ExportError < Error; end

  module DSL
    # Wrong usage of the DSL itself (unknown keyword, missing block, bad file).
    class DSLError < Error; end

    class PipelineValidationError < ValidationError
      private def default_header = "Invalid pipeline"
    end

    # Failure of one pipeline stage; keeps the stage name and the original error.
    class StageError < Error
      attr_reader :stage, :original

      def initialize(stage, original)
        @stage = stage
        @original = original
        super("stage '#{stage}' failed: #{original.message}")
      end
    end
  end
end
