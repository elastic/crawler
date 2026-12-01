#
# Copyright Elasticsearch B.V. and/or licensed to Elasticsearch B.V. under one
# or more contributor license agreements. Licensed under the Elastic License 2.0;
# you may not use this file except in compliance with the Elastic License 2.0.
#

# frozen_string_literal: true

# rubocop:disable Layout/LineLength
RSpec.describe(Crawler::OutputSink::File) do
  let(:domains) { [{ url: 'http://example.com' }] }

  context '#initialize' do
    def new_sink(config)
      Crawler::OutputSink::File.new(config)
    end

    it 'has a default output directory of ./crawled_docs' do
      config = Crawler::API::Config.new(
        domains:,
        output_sink: './crawled_docs'
      )

      expect { new_sink(config) }.to_not raise_error
      expect(config.output_dir).to eq('./crawled_docs')
    end

    it 'should create the output directory' do
      dir = '/some/directory'
      config = Crawler::API::Config.new(
        domains:,
        output_sink: 'file',
        output_dir: dir
      )
      expect(FileUtils).to receive(:mkdir_p).with(dir)
      new_sink(config)
    end
  end

  context 'filename generation' do
    config = Crawler::API::Config.new(
      domains: [{ url: 'https://example.com' }],
      output_sink: 'file'
    )
    let(:sink) { Crawler::OutputSink::File.new(config) }
    def create_crawl_result(url)
      url_obj = Crawler::Data::URL.parse(url)
      double('crawl_result', url: url_obj)
    end

    it 'removes slashes, spaces, and http/https/www prefixes' do
      test_cases = {
        'https://example.com/path/to/page/' => 'example_com_path_to_page',
        'https://www.test.com/some page.html/' => 'test_com_some_page_html',
        'https://sub.domain.com/path//double/slash/' => 'sub_domain_com_path_double_slash',
        'http://www.example.com' => 'example_com', # NOTE: there is no trailing slash in this URL
        'https://www.complex-url.com/path?param=value#fragment/' => 'complex-url_com_path_param_value_fragment',
        # the following looks scary, but it's just a long URL (over 256 characters) to test truncation
        'https://www.long-url.com/path?param=value#over-two-fifty-six-chars/this-should-be-truncated-to-only-be-two-hundred/and-fifty-six-chars-long/this-should-be-truncated-to-only-be-two-hundred/and-fifty-six-chars-long/the-tail-end-is-unique-and-must-be-preserved' =>
          'long-url_com_path_param_value_over-two-fifty-six-chars_this-should-be-truncated-to-only-be-two-hundred_and-fifty-six-chars-long_this-should-be-truncated-to-only-be-two-hundred_and-fifty-six-chars-long_the-tail-end-is-unique-and-must-be-preserved'
      }

      test_cases.each do |input, expected|
        crawl_result = create_crawl_result(input)
        result = sink.generate_filename_from_url(crawl_result)

        expect(result).to eq(expected)
        expect(result).not_to include('/')
        expect(result).not_to include(' ')
        expect(result).not_to match(/^https?_/)
        expect(result).not_to match(/^www_/)
        expect(result).not_to end_with('_')
      end
    end

    # 'https://www.example.com/' + n letters gives 'example_com_' + n letters (12 + n chars)
    def url_with_base_name_length(length)
      "https://www.example.com/#{'a' * (length - 12)}"
    end

    it 'keeps a 250-character base name unchanged' do
      result = sink.generate_filename_from_url(create_crawl_result(url_with_base_name_length(250)))

      expect(result).to eq("example_com_#{'a' * 238}")
    end

    [251, 255].each do |length|
      it "truncates a #{length}-character base name to 250 bytes, ending with a hash of the URL" do
        url = url_with_base_name_length(length)
        base_name = "example_com_#{'a' * (length - 12)}"
        url_hash = Crawler::Data::URL.parse(url).normalized_hash[0, 8]

        result = sink.generate_filename_from_url(create_crawl_result(url))

        expect(result).to eq("#{base_name[0, 128]}#{base_name[-112..]}__#{url_hash}")
        expect(result.bytesize).to eq(250)
        expect("#{result}.json".bytesize).to be <= 255
      end
    end

    it 'keeps the historical format for a base name over 255 characters: the head and the unique tail' do
      head = "example_com_#{'h' * 116}" # 128 chars
      tail = "#{'t' * 111}-unique-id" # 121 chars
      url = "https://www.example.com/#{'h' * 116}#{'m' * 300}#{tail}"

      result = sink.generate_filename_from_url(create_crawl_result(url))

      expect(result).to eq(head + tail)
      expect(result.bytesize).to eq(249)
    end
    # rubocop:enable Layout/LineLength
  end

  context '#write' do
    around do |example|
      Dir.mktmpdir do |dir|
        @dir = dir
        example.run
      end
    end

    let(:sink) do
      Crawler::OutputSink::File.new(
        Crawler::API::Config.new(domains: [{ url: 'https://www.example.com' }], output_sink: 'file', output_dir: @dir)
      )
    end

    def write_and_read_back(urls)
      urls.each { |url| sink.write(FactoryBot.build(:html_crawl_result, url:)) }
      Dir.children(@dir).map { |name| JSON.parse(File.read(File.join(@dir, name)))['url'] }
    end

    it 'writes a document whose base name is 251 to 255 characters long' do
      url = "https://www.example.com/#{'a' * 240}" # 252-character base name

      expect(write_and_read_back([url])).to eq([url])
    end

    it 'keeps both documents when a truncated name and an untruncated name share their head and tail' do
      tail = "#{'t' * 112}-unique-id" # 122 chars
      long_url = "https://www.example.com/#{'h' * 116}#{'m' * 300}#{tail}" # truncated
      short_url = "https://www.example.com/#{'h' * 116}#{tail}" # 250-character base name, not truncated

      expect(write_and_read_back([long_url, short_url])).to contain_exactly(long_url, short_url)
    end

    it 'keeps both documents when two 251 to 255-character base names share their head and tail' do
      tail = "#{'t' * 112}-unique-id" # 122 chars
      urls = %w[x y].map { |middle| "https://www.example.com/#{'h' * 116}#{middle * 3}#{tail}" } # 253 chars

      expect(write_and_read_back(urls)).to contain_exactly(*urls)
    end
  end
end
