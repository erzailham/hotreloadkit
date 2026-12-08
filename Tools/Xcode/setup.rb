require 'pathname'
require 'tempfile'
require 'fileutils'
require 'json'

begin
  gem 'xcodeproj', '>= 1.28.1'
  require 'xcodeproj'
rescue LoadError
  abort 'Setup requires the xcodeproj Ruby gem. Install it with gem install --user-install xcodeproj.'
end

module HotReloadSetup
  Objects = Xcodeproj::Project::Object
  PHASE_NAME = 'HotReloadKit'

  # Xcodeproj can drop unknown attributes while reading a newer project.
  module ProjectWarnings
    def warn(message)
      raise ArgumentError, message
    end
  end

  Xcodeproj::UI.singleton_class.prepend(ProjectWarnings)

  def self.collapse_roots(roots)
    collapsed = []
    roots.map { |path| Pathname(path).cleanpath.to_s }.uniq.sort.each do |path|
      next if collapsed.any? { |parent| path == parent || path.start_with?("#{parent}/") }

      collapsed << path
    end
    collapsed
  end

  def self.wrapper_path(project_path, target, configuration = 'Debug')
    suffix = configuration == 'Debug' ? '' : "-#{configuration.gsub(/[^A-Za-z0-9._-]+/, '-')}"
    project_path.join('HotReloadKit', "#{target.uuid}#{suffix}.xcconfig")
  end

  def self.config_include(file, wrapper)
    path = file.relative_path_from(wrapper.dirname).to_s
    raise ArgumentError, "Cannot include a configuration with quotes or newlines in its path: #{file}" if path.match?(/["\r\n]/)

    %Q(#include "#{path}"\n)
  end

  def self.validate_target_settings(config, required, configuration = 'Debug')
    conflicts = config.build_settings.each_with_object([]) do |(key, value), messages|
      name = key.split('[', 2).first
      expected = required[name]
      next unless expected

      sdk = key[/\[sdk=([^\]]+)\]/, 1]
      next if sdk && !sdk.start_with?('iphonesimulator') && !File.fnmatch?(sdk, 'iphonesimulator')

      actual = Array(value).join(' ').strip
      next if actual == expected || actual == '$(inherited)' || actual == '${inherited}'
      if name == 'OTHER_LDFLAGS'
        flags = actual.split
        next if flags.include?('$(inherited)') || flags.include?('${inherited}')
        next if flags.each_cons(2).any? { |pair| pair == %w[-Xlinker -interposable] }
        expected = '$(inherited) or -Xlinker -interposable'
      end
      messages << "#{key} is #{actual.empty? ? 'empty' : actual} (requires #{expected})."
    end
    return if conflicts.empty?

    raise ArgumentError, "#{configuration} target settings conflict with HotReloadKit. " \
                         "Remove the overriding settings or give them the required value for iOS Simulator.\n" \
                         "#{conflicts.join("\n")}"
  end

  def self.discover(project_path)
    begin
      project = Xcodeproj::Project.open(project_path)
    rescue RuntimeError => error
      raise ArgumentError, "Cannot read #{project_path}: #{error.message}"
    end
    targets = {}
    project.native_targets.each do |target|
      next unless target.product_type == 'com.apple.product-type.application'
      next unless target.platform_name == :ios

      roots = target.source_build_phase.files_references.compact
                    .select { |file| file.path.to_s.end_with?('.swift') }
                    .map { |file| file.real_path.dirname.to_s }
      target.file_system_synchronized_groups.each do |group|
        roots << Objects::GroupableHelper.real_path(group).to_s
      end
      targets[target.name] = collapse_roots(roots)
    end
    targets
  end

  def self.install(project_path, target_name, checkout, script, required, mode, configuration = 'Debug')
    begin
      project = Xcodeproj::Project.open(project_path)
    rescue RuntimeError => error
      raise ArgumentError, "Cannot read #{project_path}: #{error.message}"
    end
    target = project.native_targets.find { |candidate| candidate.name == target_name }
    unless target && target.product_type == 'com.apple.product-type.application'
      apps = project.native_targets.select { |candidate| candidate.product_type == 'com.apple.product-type.application' }
      raise ArgumentError, "No app target named #{target_name}. App targets: #{apps.map(&:name).join(', ')}"
    end

    config = target.build_configurations.find { |item| item.name == configuration }
    raise ArgumentError, "#{target_name} has no #{configuration} configuration." unless config
    sdk = config.build_settings['SDKROOT'] ||
          project.build_configurations.find { |item| item.name == configuration }&.build_settings&.fetch('SDKROOT', nil)
    if sdk && !sdk.to_s.start_with?('iphone') && !sdk.to_s.include?('$(')
      raise ArgumentError, "#{target_name} uses SDK #{sdk}. Choose an iOS app target."
    end
    validate_target_settings(config, required, configuration)

    phase = target.shell_script_build_phases.find { |item| item.name == PHASE_NAME }
    manual_phase = target.shell_script_build_phases.find do |item|
      item != phase && item.shell_script.to_s.match?(/\bxcode-prepare\b/)
    end
    if manual_phase
      raise ArgumentError, "#{target_name} already has an xcode-prepare phase (#{manual_phase.name}). Keep using that setup."
    end
    if phase && !phase.shell_script.to_s.match?(/\bxcode-prepare\b/)
      raise ArgumentError, "#{target_name} already has an unrelated phase named #{PHASE_NAME}."
    end

    project_dir = project_path.dirname
    product = target.package_product_dependencies.find { |dependency| dependency.product_name == 'HotReloadKit' }
    from_xcode = %w[check xcode].include?(mode)
    if from_xcode
      unless product && target.frameworks_build_phase.files.any? { |file| file.product_ref == product }
        raise ArgumentError, "Add the HotReloadKit library product to #{target_name} in Xcode, then run Enable Hot Reload again."
      end
    else
      package_path = checkout.relative_path_from(project_dir).to_s
      references = project.root_object.package_references
      package = references.grep(Objects::XCLocalSwiftPackageReference).find do |reference|
        reference.relative_path && project_dir.join(reference.relative_path).cleanpath == checkout
      end
      if product && product.package && product.package != package
        raise ArgumentError, "#{target_name} already links HotReloadKit from another package."
      end
    end

    wrapper = wrapper_path(project_path, target, configuration)
    existing = config.base_configuration_reference&.real_path
    anchor = config.base_configuration_reference_anchor
    if anchor
      existing = Objects::GroupableHelper.real_path(anchor).join(config.base_configuration_reference_relative_path)
    end
    engine_config = checkout.join('Tools/Xcode/HotReloadKit-Debug.xcconfig')
    if existing && existing != wrapper && !existing.file?
      raise ArgumentError, "Existing #{configuration} configuration is missing: #{existing}"
    end
    if existing == wrapper && !wrapper.file?
      raise ArgumentError, "Existing HotReloadKit configuration is missing: #{wrapper}"
    end
    wrapper_content = if existing == wrapper
                        wrapper.read
                      else
                        files = [existing, engine_config].compact.uniq
                        files.map { |file| config_include(file, wrapper) }.join
                      end
    if existing == wrapper && !wrapper_content.include?(config_include(engine_config, wrapper))
      raise ArgumentError, "The existing wrapper points to a different HotReloadKit checkout: #{wrapper}"
    end
    if existing != wrapper && wrapper.exist?
      raise ArgumentError, "Configuration already exists at #{wrapper}."
    end

    return if mode == 'check'

    puts "#{mode == 'preview' ? 'Preview' : 'Configure'} #{target_name} (#{configuration})"
    puts "  Link HotReloadKit at #{package_path}" unless from_xcode
    puts "  Use #{wrapper.relative_path_from(project_dir)}"
    puts wrapper_content.lines.map { |line| "    #{line}" }
    puts "  Run Script phase #{PHASE_NAME}"
    puts script.lines.map { |line| "    #{line}" }
    if mode == 'preview'
      puts 'Run the same command with --apply to write these changes.'
      return
    end

    unless from_xcode
      unless package
        package = project.new(Objects::XCLocalSwiftPackageReference)
        package.relative_path = package_path
        references << package
      end
      unless product
        product = project.new(Objects::XCSwiftPackageProductDependency)
        product.product_name = 'HotReloadKit'
        target.package_product_dependencies << product
      end
      product.package = package
      unless target.frameworks_build_phase.files.any? { |file| file.product_ref == product }
        link = project.new(Objects::PBXBuildFile)
        link.product_ref = product
        target.frameworks_build_phase.files << link
      end
    end

    if existing != wrapper
      config.base_configuration_reference_anchor = nil
      config.base_configuration_reference_relative_path = nil
      config.base_configuration_reference = project.main_group.new_file(wrapper.relative_path_from(project_dir).to_s, :project)
      FileUtils.mkdir_p(wrapper.dirname)
      Tempfile.create('debug', wrapper.dirname) do |file|
        file.write(wrapper_content)
        file.close
        File.rename(file.path, wrapper)
      end
    end
    phase ||= target.new_shell_script_build_phase(PHASE_NAME)
    phase.shell_script = script
    phase.always_out_of_date = '1'
    begin
      project.save
    rescue
      wrapper.delete if existing != wrapper && wrapper.exist?
      raise
    end
    puts 'Configured. Add the SwiftUI modifier or UIKit handler, then run on an iOS Simulator.' unless from_xcode
  end

  def self.configured_targets(project, project_path)
    hotreload_dir = project_path.join('HotReloadKit')
    project.native_targets.select do |target|
      has_phase = target.shell_script_build_phases.any? do |item|
        item.name == PHASE_NAME && item.shell_script.to_s.match?(/\bxcode-prepare\b/)
      end
      has_wrapper = target.build_configurations.any? do |config|
        ref_path = config.base_configuration_reference&.real_path
        ref_path && ref_path.to_s.start_with?("#{hotreload_dir}/")
      end
      has_phase || has_wrapper
    end
  end

  def self.original_config_from_wrapper(wrapper, hotreload_dir)
    return nil unless wrapper.file?

    wrapper.read.lines.each do |line|
      match = line.match(/^\s*#include\s+"([^"]+)"\s*$/)
      next unless match

      candidate = wrapper.dirname.join(match[1]).cleanpath
      next if candidate.to_s.start_with?("#{hotreload_dir}/")
      next if candidate.to_s.end_with?('Tools/Xcode/HotReloadKit-Debug.xcconfig')

      return candidate
    end
    nil
  end

  def self.uninstall(project_path, target_name, configuration, mode)
    begin
      project = Xcodeproj::Project.open(project_path)
    rescue RuntimeError => error
      raise ArgumentError, "Cannot read #{project_path}: #{error.message}"
    end

    project_dir = project_path.dirname
    hotreload_dir = project_path.join('HotReloadKit')
    target = if target_name && !target_name.empty?
               project.native_targets.find { |candidate| candidate.name == target_name }
             else
               candidates = configured_targets(project, project_path)
               raise ArgumentError, 'No targets configured with HotReloadKit were found.' if candidates.empty?
               if candidates.length > 1
                 raise ArgumentError, "Multiple targets use HotReloadKit (#{candidates.map(&:name).join(', ')}). Specify --target."
               end

               candidates.first
             end
    raise ArgumentError, "No target named #{target_name}." unless target

    config = target.build_configurations.find { |item| item.name == configuration }
    raise ArgumentError, "#{target.name} has no #{configuration} configuration." unless config

    phase = target.shell_script_build_phases.find do |item|
      item.name == PHASE_NAME && item.shell_script.to_s.match?(/\bxcode-prepare\b/)
    end
    wrapper = wrapper_path(project_path, target, configuration)
    uses_wrapper = config.base_configuration_reference&.real_path == wrapper
    has_wrapper_file = wrapper.file?
    unless phase || uses_wrapper || has_wrapper_file
      raise ArgumentError, "HotReloadKit is not configured on #{target.name} (#{configuration})."
    end

    original_path = original_config_from_wrapper(wrapper, hotreload_dir)
    other_wrappers_in_target = target.build_configurations.any? do |item|
      next false if item == config

      ref_path = item.base_configuration_reference&.real_path
      ref_path && ref_path.to_s.start_with?("#{hotreload_dir}/")
    end
    remove_phase = phase && !other_wrappers_in_target

    puts "#{mode == 'preview' ? 'Preview uninstall' : 'Uninstall'} #{target.name} (#{configuration})"
    puts "  Remove Run Script phase #{PHASE_NAME}" if remove_phase
    if uses_wrapper
      if original_path
        puts "  Restore base configuration #{original_path.relative_path_from(project_dir)}"
      else
        puts "  Clear base configuration #{wrapper.relative_path_from(project_dir)}"
      end
    end
    puts "  Delete #{wrapper.relative_path_from(project_dir)}" if has_wrapper_file

    if mode == 'preview'
      puts 'Run the same command with --apply to write these changes.'
      return
    end

    if remove_phase
      target.build_phases.delete(phase)
      phase.remove_from_project
    end

    if uses_wrapper
      old_ref = config.base_configuration_reference
      if original_path
        restored_ref = project.files.find { |file| file.real_path == original_path } ||
                       project.main_group.new_file(original_path.relative_path_from(project_dir).to_s, :project)
        config.base_configuration_reference = restored_ref
      else
        config.base_configuration_reference = nil
      end
      still_referenced = project.build_configurations.any? { |c| c.base_configuration_reference == old_ref } ||
                         project.native_targets.any? do |t|
                           t.build_configurations.any? { |c| c.base_configuration_reference == old_ref }
                         end
      old_ref.remove_from_project unless still_referenced
    end

    project.save
    wrapper.delete if has_wrapper_file

    remaining_wrappers = Dir.glob(hotreload_dir.join('*.xcconfig').to_s)
    still_configured = !configured_targets(project, project_path).empty?
    if remaining_wrappers.empty? && !still_configured && hotreload_dir.directory?
      FileUtils.rm_rf(hotreload_dir)
    end

    puts 'Uninstalled HotReloadKit build configuration. Remove the HotReloadKit package and .hotreload() / HotReload.onReload calls if no longer needed.'
  end
end

if __FILE__ == $PROGRAM_NAME
  begin
    case ARGV.first
    when '--discover'
      puts JSON.generate(HotReloadSetup.discover(Pathname(ARGV.fetch(1))))
    when '--uninstall'
      _, project, target, configuration, mode = ARGV
      HotReloadSetup.uninstall(Pathname(project), target, configuration || 'Debug', mode || 'preview')
    else
      project, target, checkout, script, required, mode, configuration = ARGV
      HotReloadSetup.install(
        Pathname(project), target, Pathname(checkout), script, JSON.parse(required), mode, configuration || 'Debug'
      )
    end
  rescue ArgumentError, SystemCallError, Xcodeproj::Informative, Nanaimo::Reader::ParseError => error
    abort "Setup failed: #{error.message}"
  end
end
