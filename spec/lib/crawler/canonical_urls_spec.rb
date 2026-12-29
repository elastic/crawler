#
# Copyright Elasticsearch B.V. and/or licensed to Elasticsearch B.V. under one
# or more contributor license agreements. Licensed under the Elastic License 2.0;
# you may not use this file except in compliance with the Elastic License 2.0.
#

# frozen_string_literal: true

RSpec.describe(Crawler::CanonicalUrls) do
  subject(:canonical_urls) { described_class.new(domains, logger) }

  let(:logger) { spy('logger') }
  let(:domain_url) { 'https://example.com' }
  let(:settings) { nil }
  let(:domains) { [{ url: domain_url, canonical_urls: settings }.compact] }
  let(:canonical_href) { 'https://example.com/canonical' }
  let(:crawl_result) do
    content = "<html><head><link rel=\"canonical\" href=\"#{canonical_href}\" /></head></html>"
    FactoryBot.build(:html_crawl_result, url: 'https://example.com/page', content:)
  end

  describe '#url_for' do
    context 'with no settings' do
      it 'returns the canonical URL' do
        expect(canonical_urls.url_for(crawl_result).to_s).to eq(canonical_href)
      end

      it 'returns nil when the page has no canonical link' do
        result = FactoryBot.build(:html_crawl_result, url: 'https://example.com/page', content: '<html></html>')

        expect(canonical_urls.url_for(result)).to be_nil
      end

      it 'returns nil when the canonical link is invalid' do
        result = FactoryBot.build(
          :html_crawl_result,
          url: 'https://example.com/page',
          content: '<html><head><link rel="canonical" href="foo%:" /></head></html>'
        )

        expect(canonical_urls.url_for(result)).to be_nil
      end

      it 'uses the defaults for a domain that has no settings' do
        result = FactoryBot.build(
          :html_crawl_result,
          url: 'https://unknown.org/page',
          content: '<html><head><link rel="canonical" href="https://unknown.org/c" /></head></html>'
        )

        expect(canonical_urls.url_for(result).to_s).to eq('https://unknown.org/c')
      end
    end

    context 'when enabled is false' do
      let(:settings) { { enabled: false } }

      it 'returns nil' do
        expect(canonical_urls.url_for(crawl_result)).to be_nil
      end
    end

    context 'with an ignore rule' do
      let(:settings) { { ignore_rules: [{ type: 'begins', pattern: '/canonical' }] } }

      it 'returns nil when the rule matches the canonical URL' do
        expect(canonical_urls.url_for(crawl_result)).to be_nil
      end

      it 'logs at debug level that the canonical URL was ignored' do
        canonical_urls.url_for(crawl_result)

        expect(logger).to have_received(:debug).with(/Ignoring canonical URL '#{canonical_href}'/)
      end

      context 'and the rule does not match' do
        let(:canonical_href) { 'https://example.com/other' }

        it 'returns the canonical URL' do
          expect(canonical_urls.url_for(crawl_result).to_s).to eq(canonical_href)
        end
      end

      context 'and the canonical URL is on another domain' do
        let(:canonical_href) { 'https://other.org/canonical' }

        it 'returns the canonical URL because rules only apply to the same domain' do
          expect(canonical_urls.url_for(crawl_result).to_s).to eq(canonical_href)
        end
      end

      context 'and matching times out' do
        before { allow_any_instance_of(Crawler::Data::Rule).to receive(:url_match?).and_raise(Timeout::Error) }

        it 'warns and returns the canonical URL' do
          expect(canonical_urls.url_for(crawl_result).to_s).to eq(canonical_href)
          expect(logger).to have_received(:warn).with(/canonical_urls.ignore_rules/)
        end
      end
    end
  end

  describe '#to_s' do
    let(:settings) { { enabled: false, ignore_rules: [{ type: 'begins', pattern: '/blog' }] } }

    it 'summarizes the settings per domain' do
      expect(canonical_urls.to_s).to eq({ 'https://example.com' => { enabled: false, ignore_rules: 1 } }.to_s)
    end
  end

  describe '#initialize' do
    context 'when settings is not a hash' do
      let(:settings) { [] }

      it 'raises an argument error' do
        expect do
          canonical_urls
        end.to raise_error(ArgumentError, 'Canonical URLs settings for https://example.com is not a hash')
      end
    end

    context 'when ignore_rules is not an array' do
      let(:settings) { { ignore_rules: 'foo' } }

      it 'raises an argument error' do
        expect do
          canonical_urls
        end.to raise_error(ArgumentError, 'Canonical URLs ignore rules for https://example.com is not an array')
      end
    end

    context 'when a rule has an invalid type' do
      let(:settings) { { ignore_rules: [{ type: 'nope', pattern: '/blog' }] } }

      it 'raises an argument error' do
        expect do
          canonical_urls
        end.to raise_error(ArgumentError, %r{ignore rule type for https://example.com must be one of})
      end
    end

    context 'when a rule is not a hash' do
      let(:settings) { { ignore_rules: ['/blog'] } }

      it 'raises an argument error' do
        expect { canonical_urls }.to raise_error(
          ArgumentError, 'Canonical URLs ignore rule for https://example.com is not a hash'
        )
      end
    end

    context 'when a rule has a non-string pattern' do
      let(:settings) { { ignore_rules: [{ type: 'contains', pattern: 2020 }] } }
      let(:canonical_href) { 'https://example.com/2020/post' }

      it 'treats the pattern as a string' do
        expect(canonical_urls.url_for(crawl_result)).to be_nil
      end
    end

    context 'when a rule has no pattern' do
      let(:settings) { { ignore_rules: [{ type: 'begins' }] } }

      it 'raises an argument error' do
        expect do
          canonical_urls
        end.to raise_error(ArgumentError, 'Canonical URLs ignore rule for https://example.com needs a pattern')
      end
    end
  end
end
