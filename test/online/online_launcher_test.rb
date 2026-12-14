# frozen_string_literal: true

require_relative '../test_helper'
require 'uri'

# El lanzador normal ya aplica la configuración online. psdk-online.bat se
# conserva como alias compatible y para el modo --check.
class OnlineLauncherTest < Minitest::Test
  ROOT = File.expand_path('../..', __dir__)
  LAUNCHER = File.join(ROOT, 'psdk.bat')
  ONLINE_ALIAS = File.join(ROOT, 'psdk-online.bat')
  ENVIRONMENT = File.join(ROOT, 'scripts', '00001 Online', '00000 0 0 OnlineEnvironment.rb')
  AUTH_CLIENT = File.join(ROOT, 'scripts', '00001 Online', '00000 AuthClient.rb')
  TOOL = File.join(ROOT, 'tools', 'verify_online_config.rb')
  DOC = File.join(ROOT, 'docs', 'nube-en-juego.md')

  def launcher
    File.read(LAUNCHER, mode: 'rb')
  end

  def online_alias
    File.read(ONLINE_ALIAS, mode: 'rb')
  end

  def test_normal_launcher_sets_every_variable_read_by_the_client
    content = launcher
    assert_includes content, 'set "DUNGEON_CRITTERS_API_URL=%s"' % 'https://dungeon-critters-staging.onrender.com'
    assert_includes content, 'set "DUNGEON_CRITTERS_CA_FILE=%PSDK_BINARY_PATH%lib\\cert.pem"'
    assert_includes content, 'set "DUNGEON_CRITTERS_COMPATIBILITY_ID=%s"' % 'source-23a04f2ae3ec4a18398d0e4ab4a9dcd26bd3f186'
    assert_includes content, 'set "DUNGEON_CRITTERS_STAGING_RESTORE=true"'
    assert_includes content, '%PSDK_BINARY_PATH%lib\\cert.pem'
  end

  def test_online_alias_keeps_the_check_mode_and_launches_the_normal_launcher
    content = online_alias
    assert_includes content, 'findstr /b /c:"set PSDK_BINARY_PATH="'
    assert_includes content, '"%~1"=="--check"'
    assert_includes content, 'call "%PROJECT_ROOT%\\psdk.bat" %*'
    assert_includes content, 'tools\\verify_online_config.rb'
  end

  def test_online_alias_does_not_contain_secrets_or_user_paths
    content = online_alias
    refute_match(%r{postgres(?:ql)?://}i, content)
    refute_match(/RESEND_API_KEY|BEGIN [A-Z ]*PRIVATE KEY|re_[A-Za-z0-9]{16,}/i, content)
    refute_match(/[A-Za-z]:\\Users\\/i, content)
    refute_match(/DUNGEON_CRITTERS_TRUSTED_PROXIES/i, content)
  end

  def test_normal_launcher_restore_url_passes_the_staging_gate
    url = launcher[/set "DUNGEON_CRITTERS_API_URL=([^"\r\n]+)"/, 1]
    uri = URI.parse(url)
    assert_equal 'https', uri.scheme
    assert_equal 'dungeon-critters-staging.onrender.com', uri.host
    assert_equal 443, uri.port
    assert_includes ['', '/'], uri.path
    assert_nil uri.userinfo
    assert_nil uri.query
    assert_nil uri.fragment
  end

  def test_check_mode_runs_the_read_only_verifier
    content = online_alias
    assert_includes content, '"%~1"=="--check"'
    assert_includes content, 'tools\\verify_online_config.rb'
    assert File.file?(TOOL), 'falta tools/verify_online_config.rb'
    tool = File.read(TOOL, mode: 'rb')
    assert_includes tool, "'--no-network'"
    refute_match(/staging_synthetic|Read-Host|request\(method: :post/i, tool)
  end

  def test_project_script_applies_online_defaults_before_auth_client
    environment = File.read(ENVIRONMENT, mode: 'rb')
    assert_includes environment, "DUNGEON_CRITTERS_OFFLINE"
    assert_includes environment, "https://dungeon-critters-staging.onrender.com"
    assert_includes environment, 'source-23a04f2ae3ec4a18398d0e4ab4a9dcd26bd3f186'
    refute_match(/RESEND_API_KEY|BEGIN [A-Z ]*PRIVATE KEY|re_[A-Za-z0-9]{16,}/i, environment)
    assert_operator File.basename(ENVIRONMENT), :<, File.basename(AUTH_CLIENT),
                    'el script de entorno debe cargarse antes que AuthClient'
  end

  def test_documentation_mentions_the_normal_launcher
    assert File.file?(DOC), 'falta docs/nube-en-juego.md'
    assert_includes File.read(DOC), 'psdk.bat'
    assert_includes File.read(File.join(ROOT, 'README.md')), 'psdk.bat'
  end
end
