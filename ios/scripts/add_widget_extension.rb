#!/usr/bin/env ruby
# Idempotently attaches the FinanceWidgetExtension target to ios/Runner.xcodeproj
# so CI (macos-latest) compiles and embeds FinanceWidgetExtension.appex into Runner.app.

require 'xcodeproj'

project_path = File.expand_path('../Runner.xcodeproj', __dir__)
project = Xcodeproj::Project.open(project_path)

runner_target = project.targets.find { |t| t.name == 'Runner' }
abort('Runner target not found') unless runner_target

ext_name = 'FinanceWidgetExtension'
if project.targets.any? { |t| t.name == ext_name }
  puts "#{ext_name} target already exists, skipping."
  exit 0
end

# Extract Runner bundle id and deployment target
runner_cfg = runner_target.build_configurations.find { |c| c.name == 'Release' } || runner_target.build_configurations.first
runner_bundle_id = runner_cfg.build_settings['PRODUCT_BUNDLE_IDENTIFIER'] || 'org.freemyfinance.freeMyFinance'
ext_bundle_id = "#{runner_bundle_id}.#{ext_name}"
deployment_target = runner_cfg.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] ||
                    project.build_configurations.first.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] ||
                    '15.0'

# Ensure Runner uses Runner.entitlements for the shared App Group
runner_target.build_configurations.each do |config|
  config.build_settings['CODE_SIGN_ENTITLEMENTS'] = 'Runner/Runner.entitlements'
end

# Add Runner.entitlements reference under Runner group if missing
runner_group = project.main_group.find_subpath('Runner', false)
if runner_group && runner_group.files.none? { |f| f.path == 'Runner.entitlements' }
  runner_group.new_file('Runner.entitlements')
end

# Create FinanceWidgetExtension target
ext_target = project.new_target(:app_extension, ext_name, :ios, deployment_target)

# Create group and add files
ext_group = project.main_group.find_subpath(ext_name, true)
ext_group.set_source_tree('<group>')
ext_group.set_path(ext_name)

swift_ref = ext_group.new_file('FinanceWidget.swift')
ext_group.new_file('Info.plist')
ext_group.new_file('FinanceWidgetExtension.entitlements')

ext_target.source_build_phase.add_file_reference(swift_ref)

# Link WidgetKit & SwiftUI frameworks
ext_target.add_system_framework('WidgetKit')
ext_target.add_system_framework('SwiftUI')

# Configure build settings
ext_target.build_configurations.each do |config|
  config.build_settings['PRODUCT_BUNDLE_IDENTIFIER'] = ext_bundle_id
  config.build_settings['PRODUCT_NAME'] = '$(TARGET_NAME)'
  config.build_settings['INFOPLIST_FILE'] = "#{ext_name}/Info.plist"
  config.build_settings['GENERATE_INFOPLIST_FILE'] = 'NO'
  config.build_settings['CODE_SIGN_ENTITLEMENTS'] = "#{ext_name}/FinanceWidgetExtension.entitlements"
  config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = deployment_target
  config.build_settings['SWIFT_VERSION'] = '5.0'
  config.build_settings['TARGETED_DEVICE_FAMILY'] = '1,2'
  config.build_settings['SKIP_INSTALL'] = 'YES'
  config.build_settings['APPLICATION_EXTENSION_API_ONLY'] = 'YES'
  config.build_settings['CODE_SIGNING_ALLOWED'] = 'NO' if config.name == 'Release'
  config.build_settings['CODE_SIGN_STYLE'] = 'Automatic'
  config.build_settings['LD_RUNPATH_SEARCH_PATHS'] = [
    '$(inherited)',
    '@executable_path/Frameworks',
    '@executable_path/../../Frameworks'
  ]
  config.build_settings['CURRENT_PROJECT_VERSION'] = '$(FLUTTER_BUILD_NUMBER)'
  config.build_settings['MARKETING_VERSION'] = '$(FLUTTER_BUILD_NAME)'
end

# Add dependency and embed copy phase in Runner
runner_target.add_dependency(ext_target)

embed_phase = runner_target.copy_files_build_phases.find { |p| p.name == 'Embed App Extensions' } ||
              runner_target.new_copy_files_build_phase('Embed App Extensions')
embed_phase.dst_subfolder_spec = '13' # PlugIns
build_file = embed_phase.add_file_reference(ext_target.product_reference)
build_file.settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }

# Place Embed App Extensions before "Thin Binary" to avoid Xcode 15+ dependency cycle inside Runner
runner_target.build_phases.delete(embed_phase)
thin_idx = runner_target.build_phases.index { |p| p.respond_to?(:name) && p.name == 'Thin Binary' }
if thin_idx
  runner_target.build_phases.insert(thin_idx, embed_phase)
else
  runner_target.build_phases << embed_phase
end

project.save
puts "Attached #{ext_name} (#{ext_bundle_id}, iOS #{deployment_target}+) to Runner.xcodeproj"
