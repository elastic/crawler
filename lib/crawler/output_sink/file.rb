#
# Copyright Elasticsearch B.V. and/or licensed to Elasticsearch B.V. under one
# or more contributor license agreements. Licensed under the Elastic License 2.0;
# you may not use this file except in compliance with the Elastic License 2.0.
#

# frozen_string_literal: true

require_dependency File.join(__dir__, 'base')

module Crawler
  module OutputSink
    class File < OutputSink::Base
      MAX_FILENAME_BYTES = 255
      EXTENSION = '.json'
      TRUNCATED_HEAD_LENGTH = 128
      LEGACY_TRUNCATED_TAIL_LENGTH = 121
      URL_HASH_LENGTH = 8

      attr_reader :dir

      def initialize(*)
        super

        @dir = config.output_dir
        raise ArgumentError, 'Missing or invalid output directory' if !dir.is_a?(String) || dir.empty?

        FileUtils.mkdir_p(dir)
      end

      def generate_filename_from_url(crawl_result)
        full_url = crawl_result.url.to_s
        full_url = full_url.chop if full_url.end_with?('/') # trim tailing slash if present

        filename = full_url
                   .gsub(/[^a-zA-Z0-9\-_]/, '_') # replace slashes with underscores
                   .squeeze('_') # remove repetitive underscores
                   .gsub(/^https?_?(www_)?/, '') # remove scheme and www

        # Most filesystems limit filenames to 255 bytes, extension included, so truncate if too long.
        # Both branches slice out the middle to retain the domain and more unique paths at the end of the URL.
        max_base_bytes = MAX_FILENAME_BYTES - EXTENSION.bytesize
        if filename.bytesize > MAX_FILENAME_BYTES
          # Historical format (128 + 121 = 249 bytes), kept so that existing filenames do not change
          filename[0, TRUNCATED_HEAD_LENGTH] + filename[-LEGACY_TRUNCATED_TAIL_LENGTH..]
        elsif filename.bytesize > max_base_bytes
          truncate_with_url_hash(filename, crawl_result, max_base_bytes)
        else
          filename
        end
      end

      def write(crawl_result)
        doc = to_doc(crawl_result)
        document_filename = "#{generate_filename_from_url(crawl_result)}#{EXTENSION}"
        system_logger.debug("Writing crawled document to #{dir}/#{document_filename}")
        result_file = "#{dir}/#{document_filename}"
        ::File.write(result_file, doc.to_json)

        success
      end

      private

      # Base names of 251 to 255 bytes could not be written before the extension was accounted for.
      # They end with "__" and a hash of the URL: normalized names never contain "__" (underscores
      # are squeezed) and historical truncated names are 249 bytes long, so these 250-byte names
      # cannot collide with names of the other formats.
      def truncate_with_url_hash(filename, crawl_result, max_base_bytes)
        suffix = "__#{crawl_result.url.normalized_hash[0, URL_HASH_LENGTH]}"
        tail_length = max_base_bytes - TRUNCATED_HEAD_LENGTH - suffix.bytesize
        filename[0, TRUNCATED_HEAD_LENGTH] + filename[-tail_length..] + suffix
      end
    end
  end
end
