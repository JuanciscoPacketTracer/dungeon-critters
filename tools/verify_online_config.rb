# frozen_string_literal: true

# Verificacion de solo lectura de la configuracion online del juego.
#
# Comprueba que las variables DUNGEON_CRITTERS_* configuran el mismo codigo de
# cliente que ejecuta el juego, valida el contrato publico del ranking contra
# la API de staging y revisa el estado local de la sesion y de la cola de
# subidas. No se autentica, no descarga partidas, no sube datos y no escribe en
# el APPDATA real del jugador: usa un directorio temporal para la sesion.
#
# Uso:
#   ruby tools/verify_online_config.rb
#   ruby tools/verify_online_config.rb --no-network
#
# Devuelve 0 si todas las comprobaciones pasan y 1 en caso contrario.

require 'base64'
require 'digest'
require 'fileutils'
require 'json'
require 'tmpdir'
require 'uri'

ROOT = File.expand_path('..', __dir__)
NO_NETWORK = ARGV.include?('--no-network')

$failures = 0
$warnings = 0

def ok(name)
  puts "OK    #{name}"
end

def warning(message)
  $warnings += 1
  puts "AVISO #{message}"
end

def failure(name, message)
  $failures += 1
  puts "FALLO #{name}: #{message}"
end

def check(name)
  yield
  ok(name)
rescue StandardError => error
  failure(name, "#{error.class}: #{error.message}")
end

def expect!(condition, message)
  raise message unless condition
end

def origin_for(base_url)
  uri = URI.parse(base_url)
  "https://#{uri.host.downcase}:#{uri.port}"
end

def read_json(path)
  JSON.parse(File.read(path, mode: 'rb'))
rescue Errno::ENOENT
  nil
end

# --- Configuracion declarada por el lanzador -------------------------------

base_url = ENV['DUNGEON_CRITTERS_API_URL'].to_s.strip
ca_file = ENV['DUNGEON_CRITTERS_CA_FILE'].to_s.strip
compatibility_id = ENV['DUNGEON_CRITTERS_COMPATIBILITY_ID'].to_s.strip
restore_setting = ENV['DUNGEON_CRITTERS_STAGING_RESTORE']
real_appdata = ENV['APPDATA'].to_s

puts 'Verificacion online (solo lectura)'
puts "API:            #{base_url.empty? ? '(sin configurar)' : base_url}"
puts "Compatibilidad: #{compatibility_id.empty? ? '(sin configurar)' : compatibility_id}"
puts "Red:            #{NO_NETWORK ? 'desactivada' : 'activada'}"
puts

launcher_path = File.join(ROOT, 'psdk-online.bat')
check('el lanzador psdk-online.bat existe y declara la configuracion') do
  expect!(File.file?(launcher_path), 'falta psdk-online.bat en la raiz del proyecto')
  launcher = File.read(launcher_path, mode: 'rb')
  declared_url = launcher[/set "DUNGEON_CRITTERS_API_URL=([^"\r\n]+)"/, 1]
  declared_compat = launcher[/set "DUNGEON_CRITTERS_COMPATIBILITY_ID=([^"\r\n]+)"/, 1]
  expect!(launcher.include?('DUNGEON_CRITTERS_STAGING_RESTORE=true'), 'el lanzador no habilita la carga de staging')
  expect!(launcher.include?('set "DUNGEON_CRITTERS_CA_FILE=%ONLINE_CA_FILE%"'),
          'el lanzador no deriva DUNGEON_CRITTERS_CA_FILE del certificado')
  expect!(launcher.include?('%PSDK_BINARY_PATH%lib\\cert.pem'), 'el lanzador no usa el bundle de certificados de PSDK')
  expect!(declared_url.to_s.strip == base_url, 'la URL del lanzador no coincide con el entorno actual')
  expect!(declared_compat.to_s.strip == compatibility_id, 'el identificador del lanzador no coincide con el entorno actual')
  expect!(!launcher.match?(/C:\\Users\\/i), 'el lanzador contiene una ruta absoluta de usuario')
end

check('las variables online estan definidas') do
  expect!(!base_url.empty?, 'falta DUNGEON_CRITTERS_API_URL')
  expect!(!ca_file.empty?, 'falta DUNGEON_CRITTERS_CA_FILE')
  expect!(!compatibility_id.empty?, 'falta DUNGEON_CRITTERS_COMPATIBILITY_ID')
end

check('la URL de la API es un origen HTTPS valido') do
  uri = URI.parse(base_url)
  expect!(uri.scheme == 'https', 'la URL debe usar HTTPS')
  expect!(!uri.host.to_s.empty?, 'la URL no tiene host')
  expect!(uri.userinfo.nil?, 'la URL no debe incluir credenciales')
  expect!(uri.query.nil? && uri.fragment.nil?, 'la URL no debe incluir query ni fragmento')
  expect!(['', '/'].include?(uri.path), 'la URL debe ser un origen sin ruta')
end

check('el archivo CA existe, no esta vacio y contiene certificados PEM') do
  expect!(File.file?(ca_file), 'el archivo CA no existe')
  expect!(File.readable?(ca_file), 'el archivo CA no es legible')
  expect!(File.size(ca_file).positive?, 'el archivo CA esta vacio')
  expect!(File.read(ca_file, 4096).include?('BEGIN CERTIFICATE'), 'el archivo CA no contiene certificados PEM')
end

check('el identificador de compatibilidad tiene un formato aceptable') do
  expect!(compatibility_id.match?(/\A[A-Za-z0-9._-]{1,255}\z/), 'el identificador contiene caracteres no permitidos')
end

# --- Carga del cliente real del juego en un APPDATA aislado ----------------

# El juego define Configs y PSDK_VERSION desde PSDK. Este verificador los
# sustituye por valores equivalentes para poder cargar los scripts sueltos.
module Configs
  Infos = Struct.new(:game_version)
  SaveConfig = Struct.new(:save_header) do
    def single_save? = false
    def unlimited_saves? = false
    def maximum_save_count = 8
  end

  def self.infos
    Infos.new(256)
  end

  def self.save_config
    SaveConfig.new('DUNCR')
  end
end unless defined?(Configs)

PSDK_VERSION = '6718' unless defined?(PSDK_VERSION)

module DungeonCritters
  module Online
    # Solo se usa si el catalogo de textos no se carga en este proceso.
    module Text
      def self.get(key, **_values)
        key.to_s
      end
    end unless const_defined?(:Text)
  end
end

isolated_appdata = Dir.mktmpdir('dungeon-critters-online-check-')
ENV['APPDATA'] = isolated_appdata

begin
  # Mismo orden relativo que usa PSDK: primero el plugin de ranking, despues
  # los scripts de la carpeta Online.
  require_relative '../scripts/00000 Plugins/00013 Ranking/00000 LeaderboardScreen'
  require_relative '../scripts/00001 Online/00000 0 ProtectedSessionStore'
  require_relative '../scripts/00001 Online/00000 AuthClient'
  require_relative '../scripts/00001 Online/00002 CloudSaveClient'

  check('el cliente de autenticacion queda configurado') do
    expect!(DungeonCritters::Online::GameAuthRuntime.configured?, 'la autenticacion online no quedo configurada')
  end

  check('el cliente de partidas en la nube queda configurado') do
    runtime = DungeonCritters::Online::CloudSaveRuntime
    expect!(runtime.configured?, 'la nube no quedo configurada (revisa URL, CA y compatibilidad)')
    expect!(runtime.api_available?, 'el cliente HTTP de la nube no esta disponible')
    expect!(runtime.compatibility_id == compatibility_id, 'la compatibilidad cargada no coincide con la variable')
  end

  expected_restore = DungeonCritters::Online.staging_restore_enabled?(base_url, restore_setting)

  check('la carga desde la nube esta configurada') do
    if restore_setting.to_s.strip == 'true'
      expect!(expected_restore == true, 'la bandera esta activa pero la URL no es la de staging permitida')
      expect!(DungeonCritters::Online::CloudSaveRuntime.remote_restore_enabled? == true,
              'la carga remota quedo desactivada en el cliente')
    else
      expect!(expected_restore == false, 'la bandera de staging tiene un valor no reconocido')
      raise 'DUNGEON_CRITTERS_STAGING_RESTORE no esta en true: la carga desde la nube no estara disponible'
    end
  end

  check('el ranking queda enlazado al menu del juego') do
    expect!(defined?(DungeonCritters::Online::LeaderboardMenuEntry), 'falta la entrada de ranking')
    expect!(!DungeonCritters::Online::LeaderboardMenuEntry.transport.nil?, 'el ranking no tiene transporte configurado')
  end

  unless NO_NETWORK
    # El plan gratuito de Render suspende la instancia sin trafico y el primer
    # arranque puede tardar; se usa un tiempo de espera amplio solo aqui.
    transport = DungeonCritters::Online::NetHttpTransport.new(
      base_url: base_url, ca_file: ca_file, open_timeout: 15, read_timeout: 90
    )

    check('la API de staging responde /health por HTTPS verificado') do
      response = transport.request(method: :get, path: '/health')
      expect!(response.code.to_i == 200, "HTTP #{response.code}")
      document = JSON.parse(response.body.to_s)
      expect!(document == { 'status' => 'ok' }, 'respuesta de salud inesperada')
    end

    check('la API expone las rutas de sesion, nube y ranking que usa el cliente') do
      %w[/v1/me/profile /v1/saves /v1/saves/1/versions].each do |path|
        response = transport.request(method: :get, path: path)
        expect!(response.code.to_i == 401, "#{path} respondio HTTP #{response.code} en lugar de 401")
      end

      refresh = transport.request(
        method: :post, path: '/v1/sessions/refresh',
        headers: { 'Content-Type' => 'application/json' },
        body: JSON.generate('refresh_token' => 'invalid-probe-token')
      )
      expect!(refresh.code.to_i == 401, "la renovacion de sesion respondio HTTP #{refresh.code}")
    end

    check('el ranking publico cumple el contrato de la pantalla del juego') do
      attempts = 0
      begin
        attempts += 1
        screen = DungeonCritters::Online::LeaderboardScreen.new(
          DungeonCritters::Online::LeaderboardMenuEntry.transport,
          authorization_headers: -> { {} }
        )
        screen.start_load
        deadline = Time.now + 90
        until screen.ready? || screen.error?
          throw 'tiempo de espera agotado al consultar el ranking' if Time.now > deadline

          screen.update
          sleep(0.2) unless screen.ready? || screen.error?
        end
        raise(screen.error.to_s) if screen.error?

        puts "      filas=#{screen.rows.length} pagina_siguiente=#{screen.has_next_page? ? 'si' : 'no'}"
      rescue StandardError
        retry if attempts < 2

        raise
      end
    end
  end

  # --- Estado local informativo (solo lectura) -----------------------------

  unless real_appdata.empty?
    session_dir = File.join(real_appdata, 'Dungeon Critters', 'sessions')
    expected_session = File.join(session_dir, "#{Digest::SHA256.hexdigest(origin_for(base_url))}.dat")
    check('existe una sesion persistente guardada para la URL de staging') do
      expect!(File.file?(expected_session), 'no hay sesion persistente; el juego pedira iniciar sesion')
    end

    pending_path = File.join(real_appdata, 'Dungeon Critters', 'cloud-save-pending.json')
    document = read_json(pending_path)
    if document.nil?
      puts 'OK    no hay subidas pendientes en la cola local'
    else
      slots = document['slots'].is_a?(Hash) ? document['slots'] : {}
      entries = slots.values.flat_map { |list| list.is_a?(Array) ? list : [] }
      conflicts = entries.count { |entry| entry['conflict'] }
      exhausted = entries.count { |entry| entry['exhausted'] }
      mismatched = entries.count do |entry|
        entry['compatibility_id'] && entry['compatibility_id'] != compatibility_id
      end
      puts "INFO  cola local: pendientes=#{entries.length} conflictos=#{conflicts} agotadas=#{exhausted}"
      warning("#{mismatched} subida(s) en cola usan otra compatibilidad; pueden requerir reintento manual") if mismatched.positive?
    end
  end
ensure
  ENV['APPDATA'] = real_appdata
  FileUtils.remove_entry(isolated_appdata) if File.directory?(isolated_appdata)
end

puts
if $failures.positive?
  puts "RESULTADO FALLO: #{$failures} comprobacion(es) fallidas, #{$warnings} aviso(s)."
  exit 1
end

puts "RESULTADO OK: configuracion online verificada, #{$warnings} aviso(s)."
exit 0
