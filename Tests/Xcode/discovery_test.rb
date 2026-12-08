require 'json'
require 'minitest/autorun'
require 'open3'
require 'tmpdir'
require 'xcodeproj'

class DiscoveryTest < Minitest::Test
  def test_finds_app_sources_in_classic_and_synchronized_groups
    Dir.mktmpdir do |directory|
      root = File.realpath(directory)
      project = Xcodeproj::Project.new(File.join(root, 'Sample.xcodeproj'))
      app = project.new_target(:application, 'Phone', :ios, '15.0')
      beta = project.new_target(:application, 'Beta', :ios, '15.0')
      project.new_target(:unit_test_bundle, 'Tests', :ios, '15.0')
      project.new_target(:application, 'Desktop', :osx, '12.0')

      shared = project.main_group.new_group('Shared', 'Shared Views')
      nested = shared.new_group('Nested', 'Nested')
      app.add_file_references([shared.new_file('Card.swift'), nested.new_file('Row.swift')])
      screens = project.new(Xcodeproj::Project::Object::PBXFileSystemSynchronizedRootGroup)
      screens.path = 'Screens'
      project.main_group.children << screens
      beta.file_system_synchronized_groups << screens
      project.save

      setup = File.expand_path('../../Tools/Xcode/setup.rb', __dir__)
      output, error, status = Open3.capture3(RbConfig.ruby, setup, '--discover', project.path.to_s)
      assert status.success?, error
      assert_equal({ 'Phone' => [File.join(root, 'Shared Views')], 'Beta' => [File.join(root, 'Screens')] },
                   JSON.parse(output))
    end
  end
end
