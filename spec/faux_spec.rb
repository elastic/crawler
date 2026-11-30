#
# Copyright Elasticsearch B.V. and/or licensed to Elasticsearch B.V. under one
# or more contributor license agreements. Licensed under the Elastic License 2.0;
# you may not use this file except in compliance with the Elastic License 2.0.
#

# frozen_string_literal: true

# Specs for the fake-site helper in spec/support/faux
RSpec.describe Faux do
  let(:site) do
    described_class.site do
      page('/dup') { body { text { 'first' } } }
      page('/dup') { body { text { 'second' } } }

      sitemap('/sitemap.xml') { link_to '/a?x=1&y=<2>' }
      sitemap_gz('/sitemap.xml.gz') { link_to '/a' }
    end
  end

  def request(path)
    env = Rack::MockRequest.env_for('/', 'HTTP_HOST' => 'example.org')
    env['PATH_INFO'] = path
    Rack::MockResponse.new(*site.call(env))
  end

  it 'serves /status so FauxCrawl can tell the site is up' do
    expect(request('/status').status).to eq(200)
  end

  it 'returns 404 for unknown paths and non-GET requests' do
    expect(request('/nope').status).to eq(404)
    expect(Rack::MockResponse.new(*site.call(Rack::MockRequest.env_for('/dup', method: 'POST'))).status).to eq(404)
  end

  it 'ignores repeated and trailing slashes in the request path' do
    expect(request('//dup//').body).to eq('<html><body>first</body></html>')
  end

  it 'serves the first route defined for a path' do
    expect(request('/dup').body).to eq('<html><body>first</body></html>')
  end

  # https://github.com/elastic/crawler/pull/577: indenting the XML put whitespace inside <loc>
  it 'writes compact, escaped sitemap XML' do
    response = request('/sitemap.xml')

    expect(response.content_type).to eq('application/xml')
    expect(response.body).to include('<loc>http://example.org/a?x=1&amp;y=&lt;2&gt;</loc>')
    expect(response.body).not_to match(/\n|>\s+</)
  end

  it 'gzips the sitemap' do
    xml = Zlib.gunzip(request('/sitemap.xml.gz').body)

    expect(xml).to include('<loc>http://example.org/a</loc>')
  end
end
