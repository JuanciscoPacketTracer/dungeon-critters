# frozen_string_literal: true

require_relative '../test_helper'
require 'open3'
require 'rbconfig'

class BattleTypeUiTest < Minitest::Test
  def test_battle_type_sprites_and_data
    script = File.expand_path('../support/battle_type_scenario.rb', __dir__)
    output, status = Open3.capture2e(RbConfig.ruby, script)
    assert status.success?, output
  end
end
