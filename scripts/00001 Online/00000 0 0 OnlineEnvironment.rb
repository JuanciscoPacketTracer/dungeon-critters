# frozen_string_literal: true

# Configuración online por defecto del proyecto.
#
# Este archivo vive en scripts/ y se carga antes que los scripts de Online
# (AuthClient, CloudSaveClient). Pokémon Studio puede regenerar Game.rb y
# psdk.bat, pero no reemplaza los scripts del proyecto; por eso la configuración
# se aplica aquí.
module DungeonCritters
  module Online
    module Environment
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
end

DungeonCritters::Online::Environment.apply!
