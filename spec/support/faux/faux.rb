#
# Copyright Elasticsearch B.V. and/or licensed to Elasticsearch B.V. under one
# or more contributor license agreements. Licensed under the Elastic License 2.0;
# you may not use this file except in compliance with the Elastic License 2.0.
#

# frozen_string_literal: true

require 'rack'
require 'rexml/document'
require 'webrick'
require 'webrick/https'
require 'zlib'

# Minimal DSL for faking websites in integration specs. Each site is a Rack app
# served over a real socket, because the crawler's HTTP client needs one.
#
#   Faux.site do
#     page('/') { body { link_to '/foo' } }
#     robots { user_agent '*' }
#   end
module Faux
  def self.site(&block)
    Class.new(Base) { instance_eval(&block) if block }
  end

  class Base
    class << self
      def routes
        @routes ||= {}
      end

      # Mirrors the old rack-mount router: GET only, exact match on the normalized path,
      # the first route defined for a path wins.
      def call(env)
        path = "/#{env['PATH_INFO']}".squeeze('/').chomp('/')
        endpoint = env['REQUEST_METHOD'] == 'GET' && routes[path.empty? ? '/' : path]
        endpoint ? endpoint.call(env) : [404, { 'Content-Type' => 'text/html', 'X-Cascade' => 'pass' }, ['Not Found']]
      end

      # FauxCrawl polls /status to know when the server is up.
      def inherited(klass)
        super
        klass.page '/status'
      end

      def page(path, &block)
        route(Element::Page, path, &block)
      end

      def sitemap(path, &block)
        route(Element::Sitemap, path, &block)
      end

      def sitemap_index(path, &block)
        route(Element::Sitemap, path, index: true, &block)
      end

      def sitemap_gz(path, &block)
        route(Element::Sitemap, path, gzip: true, &block)
      end

      def robots(path = '/robots.txt', &block)
        route(Element::Robots, path, &block)
      end

      private

      def route(element, path, options = {}, &block)
        routes[path] ||= element.new(options, &block)
      end
    end
  end

  module Element
    # A route handler. The route's block is instance_exec'd on every request and may
    # call the DSL methods below or override response_status/response_body/response_headers.
    class Base
      attr_reader :env, :options

      def initialize(options = {}, &content_block)
        @options = options
        @content_block = content_block
      end

      def call(env)
        @env = env
        @status = 200
        @headers = {}
        instance_exec(&@content_block) if @content_block
        [response_status, response_headers, response_body]
      end

      def response_status
        @status
      end

      def response_headers
        @headers['Content-Type'] = 'text/html' unless @headers.keys.any? { |k| k.casecmp?('content-type') }
        @headers
      end

      def response_body
        raise 'Must be defined in a subclass'
      end

      def status(code)
        @status = code.to_i
      end

      def headers(headers_hash)
        @headers.merge!(headers_hash || {})
      end

      def redirect(location)
        @status = 302
        @headers['Location'] = absolute_url_for(location)
      end

      def absolute_url_for(path)
        "#{env['rack.url_scheme']}://#{env['HTTP_HOST']}#{path}"
      end
    end

    class Page < Base
      def call(env)
        @head_content = []
        @body_content = []
        @head_html = ''
        @body_html = ''
        super
      end

      def response_body
        ["<html>#{@head_html}#{@body_html}</html>"]
      end

      def head(&block)
        block.call
        @head_html = "<head>#{@head_content.join("\n")}</head>"
      end

      def body(&block)
        block.call
        @body_html = "<body>#{@body_content.join("\n")}</body>"
      end

      def text(&block)
        @body_content << block.call.to_s
      end

      private

      # <meta name="robots">, used inside `head { robots 'noindex' }`
      def robots(rule)
        @head_content << %(<meta name="robots" content="#{rule}">)
      end

      def link_to(url_or_path, attributes = {})
        attrs = attributes.map { |k, v| " #{k}='#{v}'" }.join
        @body_content << %(<a href="#{url_or_path}"#{attrs}>#{url_or_path}</a>)
      end
    end

    class Sitemap < Base
      NAMESPACE = 'http://www.sitemaps.org/schemas/sitemap/0.9'

      def call(env)
        @links = []
        super
      end

      def response_headers
        @headers.merge!('Content-Type' => 'application/xml')
        super
      end

      def response_body
        doc = REXML::Document.new
        doc << REXML::XMLDecl.new('1.0', 'UTF-8')
        doc.context[:attribute_quote] = :quote
        root, item = options[:index] ? %w[sitemapindex sitemap] : %w[urlset url]
        root = doc.add_element(root, 'xmlns' => NAMESPACE)
        @links.each { |link| root.add_element(item).add_element('loc').text = link }

        # Compact output: `indent:` would put newlines and spaces inside the <loc> text.
        xml = +''
        doc.write(output: xml)
        [options[:gzip] ? gzip(xml) : xml]
      end

      def gzip(contents)
        Zlib.gzip(contents)
      end

      private

      def link_to(url_or_path)
        @links << absolute_url_for(url_or_path)
      end
    end

    # Any unknown method becomes a directive: `user_agent '*'` => "User-agent: *"
    class Robots < Base
      def call(env)
        @rules = []
        super
      end

      def sitemap(url_or_path)
        @rules << "Sitemap: #{url_or_path}\n"
      end

      def method_missing(name, *args)
        @rules << "#{name.to_s.tr('_', '-').capitalize}: #{args.first}\n"
      end

      def respond_to_missing?(*)
        true
      end

      def response_headers
        @headers.merge!('Content-Type' => 'text/plain')
        super
      end

      def response_body
        @rules
      end
    end
  end

  # Runs a site on a real WEBrick server (optionally over SSL) in a background thread.
  class Site
    attr_reader :site, :options, :server, :server_thread

    def initialize(site, options = {})
      @site = site
      @options = options
      start if options.fetch(:start, true)
    end

    def start
      puts "Faux: INFO: Starting Faux for #{site} (#{options.inspect})" if options[:debug]

      start_queue = Queue.new
      rack_opts = {
        app: site,
        Port: options[:port] || 9393,
        server: :webrick,
        StartCallback: proc { start_queue << :start }
      }

      if options[:ssl]
        rack_opts.merge!(
          SSLEnable: true,
          SSLPrivateKey: OpenSSL::PKey::RSA.new(File.read(options.fetch(:ssl_key))),
          SSLCertificate: OpenSSL::X509::Certificate.new(File.read(options.fetch(:ssl_certificate))),
          SSLCACertificateFile: options[:ssl_ca_certificate]
        )
      end

      @server ||= Rack::Server.new(rack_opts)
      @server_thread = Thread.new { server.start }
      start_queue.pop
    end

    def stop
      server.server.shutdown

      # Make sure the thread has stopped or kill it within a second
      10.times do
        break unless server_thread.alive?

        sleep(0.1)
      end
      server_thread.kill

      @server_thread = nil
      @server = nil
    end
  end
end
