# frozen_string_literal: true

# Defaults de staging para el cliente online.
#
# Pokémon Studio puede regenerar psdk.bat al iniciar el juego; por eso la
# configuración no debe depender de ese archivo. Game.rb carga este helper antes
# de PSDK y solo rellena variables que no estén definidas.
module DungeonCritters
  module OnlineEnvironment
    API_URL = 'https://dungeon-critters-staging.onrender.com'
    COMPATIBILITY_ID = 'source-23a04f2ae3ec4a18398d0e4ab4a9dcd26bd3f186'

    module_function

    def apply!
      return if ENV['DUNGEON_CRITTERS_OFFLINE'].to_s == '1'
      return unless ENV['DUNGEON_CRITTERS_API_URL'].to_s.strip.empty?

      ca_file = File.join(ENV['PSDK_BINARY_PATH'].to_s, 'lib', 'cert.pem')
      return unless File.file?(ca_file)

      ENV['DUNGEON_CRITTERS_API_URL'] ||= API_URL
      ENV['DUNGEON_CRITTERS_CA_FILE'] ||= ca_file
      ENV['DUNGEON_CRITTERS_COMPATIBILITY_ID'] ||= COMPATIBILITY_ID
      ENV['DUNGEON_CRITTERS_STAGING_RESTORE'] ||= 'true'
    end
  end
end

DungeonCritters::OnlineEnvironment.apply!
