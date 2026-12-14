# frozen_string_literal: true

require_relative 'lib/dungeon_critters_server'
require_relative 'opaque_save_api'

build = {
  'game_version' => ENV['DUNGEON_CRITTERS_GAME_VERSION'],
  'psdk_version' => ENV['DUNGEON_CRITTERS_PSDK_VERSION'],
  'compatibility_id' => ENV['DUNGEON_CRITTERS_COMPATIBILITY_ID']
}
build = nil if build.values.any? { |value| value.to_s.strip.empty? }

proxy_config = ENV['DUNGEON_CRITTERS_TRUSTED_PROXIES'].to_s.strip
client_address = unless proxy_config.empty?
                   DungeonCritters::Server::ClientAddress.new(
                     trusted_proxies: proxy_config.split(',').map(&:strip)
                   )
                 end

recovery_config = ENV.fetch('DUNGEON_CRITTERS_RECOVERY_ENABLED', 'false')
unless %w[true false].include?(recovery_config)
  raise DungeonCritters::Server::ConfigurationError, 'invalid recovery configuration'
end

run DungeonCritters::OpaqueSaves::App.new(
  fallback: DungeonCritters::Server::App.new(
    client_address: client_address,
    require_ip_limit: !client_address.nil?,
    enable_recovery: recovery_config == 'true'
  ),
  compatible_build: build
)
