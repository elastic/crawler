#
# Copyright Elasticsearch B.V. and/or licensed to Elasticsearch B.V. under one
# or more contributor license agreements. Licensed under the MIT License;
# see LICENSE file in the project root for details
#

require 'spec_helper'

describe Faux::Element::Sitemap do
  let(:site) { Class.new(Faux::Base) }

  def app
    site
  end

  it 'should return 200 by default for sitemap' do
    site.sitemap '/sitemap.xml'

    get '/sitemap.xml'
    expect(last_response.status).to eq 200
  end

  it 'should return xml' do
    site.sitemap '/sitemap.xml'

    get '/sitemap.xml'
    expect(last_response.content_type).to eq 'application/xml'
  end

  context 'sitemap of URLs' do
    it 'includes links into generated sitemap' do
      site.sitemap '/sitemap.xml' do
        link_to '/anothersite'
      end

      get '/sitemap.xml'
      expect(last_response.body).to match 'http://example.org/anothersite'
    end

    it 'supports creating relative links' do
      site.sitemap '/sitemap.xml' do
        link_to '/anothersite', :relative => true
      end

      get '/sitemap.xml'
      expect(last_response.body).to match '<loc>/anothersite</loc>'
    end
  end

  context 'sitemap index' do
    it 'defines an index' do
      site.sitemap_index '/sitemap.xml'

      get '/sitemap.xml'
      expect(last_response.body).to match 'sitemapindex'
    end

    it 'supports creating links' do
      site.sitemap_index '/sitemap.xml' do
        link_to '/sitemap_2.xml'
      end

      get '/sitemap.xml'
      expect(last_response.body).to match '<loc>http://example.org/sitemap_2.xml</loc>'
    end
  end

  # REXML's doc.write(indent: 2) inserts newlines/indentation inside text nodes,
  # which changes <loc>, <title>, and <content> values. We write compact XML instead.
  # These examples parse the body; older specs matched substrings and still passed.
  # https://github.com/elastic/crawler/pull/577
  context 'XML output' do
    it 'is well-formed, UTF-8 declared and escapes special characters' do
      site.sitemap '/sitemap.xml' do
        link_to '/a?x=1&y=<2>', :relative => true
      end

      get '/sitemap.xml'
      doc = REXML::Document.new(last_response.body)
      expect(doc.xml_decl.encoding).to eq 'UTF-8'
      expect(doc.root.namespace).to eq 'http://www.sitemaps.org/schemas/sitemap/0.9'
      expect(doc.root.elements['url/loc'].text).to eq '/a?x=1&y=<2>'
    end

    it 'gzips a parseable document' do
      site.sitemap_gz '/sitemap.xml.gz' do
        link_to '/a', :relative => true
      end

      get '/sitemap.xml.gz'
      xml = Zlib::GzipReader.new(StringIO.new(last_response.body)).read
      expect(REXML::Document.new(xml).root.elements['url/loc'].text).to eq '/a'
    end
  end
end
