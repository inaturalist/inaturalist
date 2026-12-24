begin
  require File.dirname(__FILE__) + '/../../../spec/spec_helper'
rescue LoadError
  puts "You need to install rspec in your base app"
  exit
end
require File.dirname(__FILE__) + '/class_matchers'

# Load our custom matchers
RSpec.configure do |config|
  config.include ClassMatchers
end

plugin_spec_dir = File.dirname(__FILE__)
ActiveRecord::Base.logger = Logger.new(plugin_spec_dir + "/debug.log")
