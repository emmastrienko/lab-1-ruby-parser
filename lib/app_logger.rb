# frozen_string_literal: true

module WebDataCollector
  # Builds a stdlib Logger that writes to a log file and (optionally) to the console.
  module AppLogger
    # Fan-out IO: Logger only needs #write and #close.
    class MultiIO
      def initialize(*targets)
        @targets = targets
      end

      def write(*args)
        @targets.each { |t| t.write(*args) }
      end

      def close
        @targets.each { |t| t.close unless [$stdout, $stderr].include?(t) || t.closed? }
      end
    end

    module_function

    def build(level: "info", file: nil, stdout: true)
      targets = []
      if file
        FileUtils.mkdir_p(File.dirname(file))
        io = File.open(file, "a", encoding: "UTF-8")
        io.sync = true
        targets << io
      end
      targets << $stdout if stdout

      logger = Logger.new(targets.empty? ? File::NULL : MultiIO.new(*targets))
      logger.level = Logger::Severity.const_get(level.to_s.upcase)
      logger.formatter = method(:format_line)
      logger
    rescue SystemCallError => e
      raise ConfigurationError, "cannot open log file '#{file}': #{e.message}"
    rescue NameError
      raise ConfigurationError, "unknown log level '#{level}'"
    end

    def format_line(severity, time, _progname, message)
      text = message.is_a?(Exception) ? "#{message.class}: #{message.message}" : message.to_s
      "#{time.strftime('%Y-%m-%d %H:%M:%S')} #{severity.ljust(5)} #{text}\n"
    end
  end
end
