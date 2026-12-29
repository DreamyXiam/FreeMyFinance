#!/usr/bin/env ruby
# Idempotently configures Runner alternate app icon assets in ios/Runner.xcodeproj.
# iOS app extensions (WidgetKit / Share Extension) and App Group entitlements are
# intentionally NOT attached so unsigned IPAs sign cleanly with personal/wildcard certificates.

require 'xcodeproj'

project_path = File.expand_path('../Runner.xcodeproj', __dir__)
project = Xcodeproj::Project.open(project_path)

runner_target = project.targets.find { |t| t.name == 'Runner' }
abort('Runner target not found') unless runner_target

runner_target.build_configurations.each do |config|
  config.build_settings['ASSETCATALOG_COMPILER_INCLUDE_ALL_APPICON_ASSETS'] = 'YES'
  config.build_settings.delete('CODE_SIGN_ENTITLEMENTS')
end

# Remove previously attached extension targets and PlugIns embed phase if present.
%w[FinanceWidgetExtension FinanceShareExtension].each do |ext_name|
  ext_target = project.targets.find { |t| t.name == ext_name }
  next unless ext_target

  runner_target.dependencies.delete_if { |d| d.target == ext_target }
  ext_target.remove_from_project
end

embed_phase = runner_target.copy_files_build_phases.find { |p| p.name == 'Embed App Extensions' }
embed_phase&.remove_from_project

project.save
puts 'Configured Runner alternate app icons (extensions & App Group disabled).'

