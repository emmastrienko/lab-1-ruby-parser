# frozen_string_literal: true

require "mechanize"

module WebDataCollector
  Response = Struct.new(:body, :url, :encoding)

  # Downloads pages with Mechanize: timeouts, retries with back-off,
  # robots.txt support and translation of low-level errors into NetworkError.
  #
  # Anything responding to #fetch(url) -> Response can replace it
  # (tests use an in-memory fake, so they never touch the network).
  class HttpFetcher
    DEFAULT_USER_AGENT = "WebDataCollector/#{VERSION} (educational lab project)".freeze
    RETRYABLE_HTTP_CODES = %w[408 429 500 502 503 504].freeze
    NETWORK_ERRORS = [
      Timeout::Error, SocketError, SystemCallError, EOFError, OpenSSL::SSL::SSLError,
      Net::HTTP::Persistent::Error
    ].freeze

    def initialize(timeout: 15, retries: 2, user_agent: nil, respect_robots: true,
                   logger: Logger.new(nil), backoff: 1.0)
      @timeout = timeout
      @retries = retries
      @user_agent = user_agent || DEFAULT_USER_AGENT
      @respect_robots = respect_robots
      @logger = logger
      @backoff = backoff
    end

    def fetch(url)
      attempt = 0
      begin
        attempt += 1
        page = agent.get(url)
        encoding = page.respond_to?(:encoding) ? page.encoding : nil
        Response.new(page.body.to_s, page.uri.to_s, encoding)
      rescue Mechanize::RobotsDisallowedError
        raise NetworkError, "access to #{url} is disallowed by robots.txt"
      rescue Mechanize::ResponseCodeError => e
        code = e.response_code.to_s
        if RETRYABLE_HTTP_CODES.include?(code) && attempt <= @retries
          pause(attempt, url, "HTTP #{code}")
          retry
        end
        raise NetworkError, "HTTP #{code} received from #{url}"
      rescue *NETWORK_ERRORS => e
        if attempt <= @retries
          pause(attempt, url, "#{e.class}: #{e.message}")
          retry
        end
        raise NetworkError, "cannot fetch #{url}: #{e.class}: #{e.message} (after #{attempt} attempt(s))"
      rescue Mechanize::Error, URI::Error, ArgumentError => e
        raise NetworkError, "cannot fetch #{url}: #{e.message}"
      end
    end

    private

    def pause(attempt, url, reason)
      wait = @backoff * (2**(attempt - 1))
      @logger.warn("#{reason} while fetching #{url}; retry #{attempt}/#{@retries} in #{wait}s")
      sleep(wait)
    end

    def agent
      @agent ||= Mechanize.new do |a|
        a.user_agent = @user_agent
        a.open_timeout = @timeout
        a.read_timeout = @timeout
        a.robots = @respect_robots
        a.max_history = 1
        a.follow_meta_refresh = false
      end
    end
  end
end
