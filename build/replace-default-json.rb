# Remove the superseded Ruby default implementation, not just its scan metadata.
# EXCEPTION: TYPESCRIPT-FIRST-POLICY — Ruby-only runtime image has no Node interpreter.
# Runtime and standalone Ruby commands use the patched, compiled bundled gem.
require 'rubygems'
require 'rbconfig'
require 'fileutils'

replacement = Gem::Specification.find_all_by_name('json').find { |spec| spec.version.to_s == '2.21.2' && !spec.default_gem? }
raise 'Patched JSON gem missing' unless replacement && replacement.full_gem_path.start_with?('/gems/')
obsolete = Gem::Specification.find_all_by_name('json').find(&:default_gem?)
raise 'Unexpected Ruby default JSON' unless obsolete&.version&.to_s == '2.9.1'

paths = [
  File.join(RbConfig::CONFIG.fetch('rubylibdir'), 'json.rb'),
  File.join(RbConfig::CONFIG.fetch('rubylibdir'), 'json'),
  File.join(RbConfig::CONFIG.fetch('archdir'), 'json'),
  obsolete.full_gem_path,
  obsolete.extension_dir,
  obsolete.loaded_from
]
raise 'Unexpected default JSON location' unless paths.all? { |path| path.start_with?('/usr/local/lib/ruby/') }
paths.each { |path| FileUtils.rm_rf(path) }
Gem::Specification.reset
require 'json'
raise 'JSON replacement not active' unless JSON::VERSION == '2.21.2'
raise 'Obsolete JSON remains registered' if Gem::Specification.find_all_by_name('json').any? { |spec| spec.version.to_s == '2.9.1' }
puts "Patched JSON active for standalone Ruby: #{JSON::VERSION}"
