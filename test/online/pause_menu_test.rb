# frozen_string_literal: true

require_relative '../test_helper'
require 'open3'
require 'rbconfig'

class PauseMenuTest < Minitest::Test
  def test_pause_menu_actions_and_scrolling
    script = File.expand_path('../support/pause_menu_scenario.rb', __dir__)
    [
      { 'LANGUAGE' => 'es', 'ICON_HEIGHT' => '198' },
      { 'LANGUAGE' => 'en', 'ICON_HEIGHT' => '264', 'EXTRA_OPTIONS' => '15' },
      { 'LANGUAGE' => 'en', 'ICON_HEIGHT' => '198', 'HIDE_ONLINE' => '1' }
    ].each do |environment|
      output, status = Open3.capture2e(environment, RbConfig.ruby, script)
      assert status.success?, output
    end
  end
end
