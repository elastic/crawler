#
# Copyright Elasticsearch B.V. and/or licensed to Elasticsearch B.V. under one
# or more contributor license agreements. Licensed under the Elastic License 2.0;
# you may not use this file except in compliance with the Elastic License 2.0.
#

# frozen_string_literal: true

module Crawler
  # Per-domain settings that control whether <link rel="canonical"> tags are used for a crawl result:
  #   enabled:             use canonical URLs at all (default: true)
  #   ignore_rules:        crawl-rule-style type/pattern rules; matching canonical URLs on the same domain are ignored
  class CanonicalUrls
    RULE_TYPES = %w[begins ends contains regex].freeze

    def initialize(domains, system_logger)
      @system_logger = system_logger
      # Top-level enabled/ignore_rules are the defaults for domains without their own settings
      @settings = { enabled: true, ignore_rules: [], canonical_urls: {} }
      @settings[:canonical_urls].merge!(
        domains.to_h { |domain| [domain[:url], parse(domain[:url], domain[:canonical_urls] || {})] }
      )
    end

    # Returns the canonical URL to use for the crawl result, or nil if there is none or it should be ignored
    def url_for(crawl_result)
      settings = @settings[:canonical_urls].fetch(crawl_result.url.domain_name, @settings)
      return unless settings[:enabled]

      canonical_link = crawl_result.canonical_link
      return unless canonical_link&.valid?

      canonical_url = canonical_link.to_url
      if ignored?(canonical_url, crawl_result.url, settings)
        @system_logger.debug(
          "Ignoring canonical URL '#{canonical_url}' on '#{crawl_result.url}' (canonical_urls.ignore_rules)"
        )
        return
      end

      canonical_url
    end

    # Short summary for the config log output
    def to_s
      summary = @settings[:canonical_urls].transform_values do |s|
        { enabled: s[:enabled], ignore_rules: s[:ignore_rules].size }
      end
      summary.to_s
    end

    private

    def ignored?(canonical_url, crawled_url, settings)
      settings[:ignore_rules].any? { |rule| rule.url_match?(canonical_url) }
    rescue Timeout::Error
      @system_logger.warn(
        "Timeout while matching canonical_urls.ignore_rules against canonical URL '#{canonical_url}' " \
        "on '#{crawled_url}'. Keeping the canonical URL."
      )
      false
    end

    def parse(url, settings)
      raise ArgumentError, "Canonical URLs settings for #{url} is not a hash" unless settings.is_a?(Hash)

      rules = settings[:ignore_rules] || []
      raise ArgumentError, "Canonical URLs ignore rules for #{url} is not an array" unless rules.is_a?(Array)

      {
        enabled: settings.fetch(:enabled, true),
        ignore_rules: rules.map { |rule| build_rule(url, rule) }
      }
    end

    def build_rule(url, rule)
      raise ArgumentError, "Canonical URLs ignore rule for #{url} is not a hash" unless rule.is_a?(Hash)
      unless RULE_TYPES.include?(rule[:type])
        raise ArgumentError, "Canonical URLs ignore rule type for #{url} must be one of: #{RULE_TYPES.join(', ')}"
      end

      pattern = rule[:pattern].to_s
      raise ArgumentError, "Canonical URLs ignore rule for #{url} needs a pattern" if pattern.blank?

      url_pattern = Regexp.new(Crawler::Utils.url_pattern(url, rule[:type], pattern))
      # Same matching as crawl rules; the :deny policy is only a placeholder here
      Crawler::Data::Rule.new(Crawler::Data::Rule::DENY, url_pattern:)
    end
  end
end
