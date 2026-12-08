require 'fileutils'
require 'json'
require 'minitest/autorun'
require 'open3'
require 'pathname'
require 'tmpdir'
require 'xcodeproj'

class SetupTest < Minitest::Test
  REPO_ROOT = File.expand_path('../..', __dir__)
  SETUP_SCRIPT = File.join(REPO_ROOT, 'Tools/Xcode/setup.rb')
  REQUIRED_SETTINGS = {
    'HOTRELOADKIT_ENABLED' => 'YES',
    'OTHER_LDFLAGS' => '$(inherited) -Xlinker -interposable',
    'EMIT_FRONTEND_COMMAND_LINES' => 'YES',
    'ENABLE_DEBUG_DYLIB' => 'NO',
    'COMPILATION_CACHE_ENABLE_CACHING' => 'NO',
    'SWIFT_ENABLE_BATCH_MODE' => 'NO',
    'ENABLE_USER_SCRIPT_SANDBOXING' => 'NO',
  }.freeze

  def run_setup(*args)
    Open3.capture3(RbConfig.ruby, SETUP_SCRIPT, *args)
  end

  def sample_script(configuration = 'Debug')
    <<~SH
      [ "$CONFIGURATION" = #{configuration} ] && [ "$PLATFORM_NAME" = iphonesimulator ] || exit 0
      exec "$SRCROOT"/hotreloadkit xcode-prepare --validate-settings --source "$SRCROOT"/App
    SH
  end

  def create_project(root, name: 'Demo.xcodeproj', target_name: 'Demo', existing_config: nil, extra_config: nil)
    project_path = File.join(root, name)
    project = Xcodeproj::Project.new(project_path)
    target = project.new_target(:application, target_name, :ios, '15.0')
    if extra_config
      debug = target.build_configurations.find { |c| c.name == 'Debug' }
      custom = project.new(Xcodeproj::Project::Object::XCBuildConfiguration)
      custom.name = extra_config
      custom.build_settings = debug.build_settings.dup
      target.build_configuration_list.build_configurations << custom
    end
    if existing_config
      config_file = File.join(root, existing_config)
      FileUtils.mkdir_p(File.dirname(config_file))
      File.write(config_file, "OTHER_LDFLAGS = $(inherited) -ObjC\n")
      ref = project.main_group.new_file(existing_config, :project)
      target.build_configurations.find { |c| c.name == 'Debug' }.base_configuration_reference = ref
    end
    project.save
    [project_path, target.uuid]
  end

  def test_install_preview_apply_idempotency_and_uninstall_restore_existing_xcconfig
    Dir.mktmpdir do |directory|
      root = File.realpath(directory)
      project_path, uuid = create_project(root, existing_config: 'Configs/Debug.xcconfig')

      # Preview makes no changes
      stdout, stderr, status = run_setup(
        project_path, 'Demo', REPO_ROOT, sample_script, JSON.generate(REQUIRED_SETTINGS), 'preview', 'Debug'
      )
      assert status.success?, stderr
      assert_includes stdout, 'Preview Demo (Debug)'
      refute File.exist?(File.join(project_path, 'HotReloadKit', "#{uuid}.xcconfig"))

      # Apply writes wrapper including original config and adds Run Script phase
      stdout, stderr, status = run_setup(
        project_path, 'Demo', REPO_ROOT, sample_script, JSON.generate(REQUIRED_SETTINGS), 'apply', 'Debug'
      )
      assert status.success?, stderr
      assert_includes stdout, 'Configure Demo (Debug)'

      wrapper = File.join(project_path, 'HotReloadKit', "#{uuid}.xcconfig")
      assert File.file?(wrapper)
      wrapper_text = File.read(wrapper)
      assert_includes wrapper_text, '#include "../../Configs/Debug.xcconfig"'
      assert_includes wrapper_text, 'Tools/Xcode/HotReloadKit-Debug.xcconfig'

      # Re-applying is idempotent
      _, stderr, status = run_setup(
        project_path, 'Demo', REPO_ROOT, sample_script, JSON.generate(REQUIRED_SETTINGS), 'apply', 'Debug'
      )
      assert status.success?, stderr

      # Uninstall preview does not mutate
      stdout, stderr, status = run_setup('--uninstall', project_path, 'Demo', 'Debug', 'preview')
      assert status.success?, stderr
      assert_includes stdout, 'Preview uninstall Demo (Debug)'
      assert_includes stdout, 'Restore base configuration Configs/Debug.xcconfig'
      assert File.file?(wrapper)

      # Uninstall apply restores original base xcconfig and removes phase & HotReloadKit dir
      stdout, stderr, status = run_setup('--uninstall', project_path, '', 'Debug', 'apply')
      assert status.success?, stderr
      assert_includes stdout, 'Uninstalled HotReloadKit'
      refute File.exist?(File.join(project_path, 'HotReloadKit'))

      reopened = Xcodeproj::Project.open(project_path)
      target = reopened.native_targets.first
      debug = target.build_configurations.find { |c| c.name == 'Debug' }
      assert_equal Pathname(File.join(root, 'Configs/Debug.xcconfig')), debug.base_configuration_reference.real_path
      assert_empty target.shell_script_build_phases.select { |p| p.name == 'HotReloadKit' }
    end
  end

  def test_install_and_uninstall_custom_configuration
    Dir.mktmpdir do |directory|
      root = File.realpath(directory)
      project_path, uuid = create_project(root, extra_config: 'Debug-Staging')

      _, stderr, status = run_setup(
        project_path, 'Demo', REPO_ROOT, sample_script('Debug-Staging'),
        JSON.generate(REQUIRED_SETTINGS), 'apply', 'Debug-Staging'
      )
      assert status.success?, stderr

      wrapper = File.join(project_path, 'HotReloadKit', "#{uuid}-Debug-Staging.xcconfig")
      assert File.file?(wrapper)

      reopened = Xcodeproj::Project.open(project_path)
      target = reopened.native_targets.first
      assert_nil target.build_configurations.find { |c| c.name == 'Debug' }.base_configuration_reference
      assert_equal Pathname(wrapper),
                   target.build_configurations.find { |c| c.name == 'Debug-Staging' }.base_configuration_reference.real_path

      _, stderr, status = run_setup('--uninstall', project_path, 'Demo', 'Debug-Staging', 'apply')
      assert status.success?, stderr
      refute File.exist?(wrapper)

      reopened = Xcodeproj::Project.open(project_path)
      target = reopened.native_targets.first
      assert_nil target.build_configurations.find { |c| c.name == 'Debug-Staging' }.base_configuration_reference
    end
  end

  def test_validate_target_settings_rejects_conflicts_and_accepts_inherited_ldflags
    Dir.mktmpdir do |directory|
      root = File.realpath(directory)
      project_path, = create_project(root)

      project = Xcodeproj::Project.open(project_path)
      debug = project.native_targets.first.build_configurations.find { |c| c.name == 'Debug' }
      debug.build_settings['ENABLE_DEBUG_DYLIB'] = 'YES'
      debug.build_settings['OTHER_LDFLAGS'] = '-ObjC'
      project.save

      _, stderr, status = run_setup(
        project_path, 'Demo', REPO_ROOT, sample_script, JSON.generate(REQUIRED_SETTINGS), 'preview', 'Debug'
      )
      refute status.success?
      assert_includes stderr, 'ENABLE_DEBUG_DYLIB is YES (requires NO)'
      assert_includes stderr, 'OTHER_LDFLAGS is -ObjC (requires $(inherited) or -Xlinker -interposable)'

      debug.build_settings.delete('ENABLE_DEBUG_DYLIB')
      debug.build_settings['OTHER_LDFLAGS'] = '$(inherited) -ObjC'
      project.save

      _, stderr, status = run_setup(
        project_path, 'Demo', REPO_ROOT, sample_script, JSON.generate(REQUIRED_SETTINGS), 'preview', 'Debug'
      )
      assert status.success?, stderr
    end
  end

  def test_xcode_mode_requires_linked_hotreloadkit_product
    Dir.mktmpdir do |directory|
      root = File.realpath(directory)
      project_path, = create_project(root)

      _, stderr, status = run_setup(
        project_path, 'Demo', REPO_ROOT, sample_script, JSON.generate(REQUIRED_SETTINGS), 'check', 'Debug'
      )
      refute status.success?
      assert_includes stderr, 'Add the HotReloadKit library product to Demo in Xcode'
    end
  end
end
