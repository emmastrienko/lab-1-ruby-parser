# frozen_string_literal: true

module WebDataCollector
  # Entry points of the pipeline DSL.
  #
  # Security note: no string is ever passed to eval/instance_eval. A DSL file is
  # an ordinary Ruby file loaded with Kernel#load (like a Rakefile or Gemfile);
  # its blocks are run with instance_eval(&block) against builder objects that
  # expose only the explicit DSL keywords and reject everything else.
  # As with any Ruby config file, only load DSL files you trust.
  module DSL
    # Makes `pipeline "Name" do ... end` available at the top level of a DSL file.
    module TopLevel
      def pipeline(name, &block) = DSL.define(name, &block)
    end

    module_function

    def define(name, &block)
      pipeline = PipelineBuilder.new(name).build(&block)
      Thread.current[:wdc_pipelines]&.push(pipeline)
      pipeline
    end

    # Loads a DSL file and returns the Pipeline objects it defines (not yet executed).
    def load_file(path)
      full = File.expand_path(path)
      full = WebDataCollector.resolve_path(path) unless File.file?(full)
      raise DSLError, "DSL file not found: #{path}" unless File.file?(full)
      raise DSLError, "DSL file must be a .rb file: #{path}" unless File.extname(full) == ".rb"

      TOPLEVEL_BINDING.receiver.extend(TopLevel)
      Thread.current[:wdc_pipelines] = []
      Kernel.load(full)
      pipelines = Thread.current[:wdc_pipelines]
      raise DSLError, "no pipelines defined in #{path} (expected `pipeline \"Name\" do ... end`)" if pipelines.empty?

      pipelines
    rescue SyntaxError => e
      raise DSLError, "syntax error in DSL file #{path}: #{e.message}"
    rescue NameError => e
      raise DSLError, "error in DSL file #{path}: #{e.message}"
    ensure
      Thread.current[:wdc_pipelines] = nil
    end
  end
end
