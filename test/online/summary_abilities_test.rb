# frozen_string_literal: true

require_relative '../test_helper'
require 'open3'
require 'rbconfig'

class SummaryAbilitiesTest < Minitest::Test
  def test_summary_pages_and_ability_descriptions
    script = File.expand_path('../support/summary_abilities_scenario.rb', __dir__)
    output, status = Open3.capture2e(RbConfig.ruby, script)
    assert status.success?, output
  end
end
