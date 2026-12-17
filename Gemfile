# frozen_string_literal: true

# # Unless we are in a deployment mode or are running from a script bundle, show a warning
is_install_or_update = (ARGV.empty? || ARGV.include?('install') || ARGV.include?('update'))
not_deployment_mode = !ARGV.include?('--deployment')

if File.basename($PROGRAM_NAME) == 'bundle' && is_install_or_update && not_deployment_mode && !ENV['SCRIPT_BUNDLE'] && !$printed_bundle_warning
  require_relative 'script/support/string_colors'
  puts
  puts 'WARNING: You seem to be running a bundle install command directly. This is not recommended.'.yellow
  puts
  puts "Please note: You need to use the #{'./script/bundle'.yellow} script for managing gems to ensure proper rubygems caching within the repository."
  puts 'If you are in a deployment/CI situation, please use the --deployment flag for bundle install'
  puts
  # Only show the warning once
  $printed_bundle_warning = true
end

supported_bundler_version = "~> #{File.read(File.join(__dir__, '.bundler-version')).strip}"

source 'https://rubygems.org'
gem 'bundler', supported_bundler_version

group :default do
  # 8.0.5.2+ clears CVE-2026-126080 (safe_constantize DoS), CVE-2026-33176 / CVE-2026-33169 /
  # CVE-2026-33170. The 7.2 line has no fix, and 8.x needs Ruby 3.2+, hence JRuby 10.
  # Stay on 8.0: 8.1 serializes all #to_json through one shared JSON::Coder, which is not
  # thread-safe on JRuby with json < 3.2.0 and raises JSON::NestingError under concurrent crawl
  # threads (ruby/json#1064). json >= 3.2 is blocked by rubocop's `json ~> 2.3` requirement.
  gem 'activesupport', '~> 8.0.5', '>= 8.0.5.2'
  gem 'addressable', '>= 2.10.0'
  # lib/crawler/coordinator.rb requires benchmark; it stops being a default gem in Ruby 4.0
  gem 'benchmark'
  gem 'concurrent-ruby', '~> 1.3.7'
  gem 'dry-cli', '~> 0.7.0'
  # bin/crawler requires getoptlong, which is no longer a default gem as of Ruby 3.4
  gem 'getoptlong'
  gem 'elasticsearch', '~> 8.14.0'
  gem 'json-schema', '~> 4.3.0'
  gem 'rexml', '~> 3.4.2'

  gem 'rufus-scheduler', '~> 3.9.1'

  # Gems that need jruby as the platform
  gem 'bson', '~> 5.2', platform: :jruby
  gem 'bigdecimal', '~> 3.1.7', platform: :jruby
  # JRuby 10.0.8.0 ships json 2.16.0 as a default gem (CVE-2026-33210)
  gem 'json', '>= 2.19.2', platform: :jruby
  gem 'racc', '~> 1.7.3', platform: :jruby
  gem 'thread_safe', '~> 0.3.6', platform: :jruby

  # We need to bundle TZ data because on windows and in some minimal Linux installations there is
  # no system-level TZ data info and the app blows up when trying to use timezone information
  # See https://github.com/tzinfo/tzinfo/wiki/Resolving-TZInfo::DataSourceNotFound-Errors for details
  gem 'tzinfo-data', '~> 1.2024.1'

end

group :development do
  gem 'rubocop', '~> 1.63'
  gem 'rubocop-performance', '1.11.5'
  gem 'ruby-debug-ide'
  gem 'ruby-debug-base', '0.11.0', platform: :jruby
  gem 'pry-remote'
  gem 'pry-nav'
end

group :test do
  gem 'rspec', '~> 3.13.0'
  gem 'webmock', '~> 3.23.1'
  gem 'simplecov'
  gem 'simplecov-material', require: false

  gem 'webrick', '~> 1.8.2'
end

group :development, :test do
  gem 'rack', '~> 2.2.23'
  gem 'httpclient'
  # httpclient requires mutex_m, which is no longer a default gem as of Ruby 3.4
  gem 'mutex_m'
  gem 'pry', '~> 0.14.2', platform: :jruby
  gem 'factory_bot', '~> 6.5', require: false
end
