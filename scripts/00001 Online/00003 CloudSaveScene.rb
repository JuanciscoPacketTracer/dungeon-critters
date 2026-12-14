# frozen_string_literal: true

module DungeonCritters
  module Online
    class CloudSaveMenuEntry
      class << self
        def register_with(menu)
          menu.register_button(:open_cloud_saves) { true }
          menu.prepend(MenuMethods) unless menu.ancestors.include?(MenuMethods)
        end
      end

      module MenuMethods
        def open_cloud_saves
          local_only = !CloudSaveRuntime.configured? || !GameAuthRuntime.configured? ||
                       !GameAuthRuntime.authenticated? || !GameAuthRuntime.email_verified?
          call_scene(
            CloudSaveScene,
            CloudSaveRuntime.client,
            CloudSaveRuntime.local_slot,
            CloudSaveRuntime.compatibility_id,
            false,
            local_only
          )
        end
      end
    end

    CloudSaveMenuEntry.register_with(GamePlay::Menu) if defined?(GamePlay::Menu)

    class PublicProfileMenuEntry
      class << self
        def register_with(menu)
          menu.register_button(:open_public_profile) do
            CloudSaveRuntime.api_available? && GameAuthRuntime.configured? &&
              GameAuthRuntime.authenticated? && GameAuthRuntime.email_verified?
          end
          menu.prepend(MenuMethods) unless menu.ancestors.include?(MenuMethods)
        end
      end

      module MenuMethods
        def open_public_profile
          call_scene(PublicProfileScene, CloudSaveRuntime.client)
        end
      end
    end

    PublicProfileMenuEntry.register_with(GamePlay::Menu) if defined?(GamePlay::Menu)

    if defined?(GamePlay::BaseCleanUpdate)
      class PublicProfileScene < GamePlay::BaseCleanUpdate
        def initialize(client)
          super()
          @client = client
          @operation = @client.request_async(method: :get, path: '/v1/me/profile')
          @alias_name = +''
          @status = Text.get(:profile_loading)
          @running = true
          @saving = false
          @ready = false
          @editing_alias = false
          @operation_kind = :load
        end

        def update_inputs
          if (text = Input.get_text)
            Input.clear
            if text.include?("\e")
              @running = false
              return false
            end
            if @ready && !@operation && !@saving
              submit = false
              text.each_char do |character|
                case character.ord
                when 10, 13
                  submit = true
                when 8, 32..Float::INFINITY
                  @alias_name = +'' unless @editing_alias
                  @editing_alias = true
                  character.ord == 8 ? @alias_name.chop! : @alias_name << character
                end
              end
              return submit_alias if submit
            end
          end
          if Input.trigger?(:B) && !TextInputControls.shift_pressed?
            @running = false
            return false
          end
          submit_alias if Input.trigger?(:A) && !@operation && !@saving

          true
        end

        def update_graphics
          @base_ui&.update_background_animation
          if @operation
            response = @operation.poll
            if response
              @operation = nil
              if !response.status.to_i.between?(200, 299)
                @status = profile_error(response)
                @saving = false
              else
                profile = JSON.parse(response.body.to_s)
                @alias_name = profile.fetch('public_alias').to_s
                @editing_alias = false
                if @operation_kind == :load
                  @ready = true
                  @status = Text.get(:profile_choose)
                else
                  @status = Text.get(:profile_updated)
                  @saving = false
                end
              end
            end
          end
          @alias_text.text = Text.get(:alias_field, alias: @alias_name) if @alias_text
          update_status_text
        rescue StandardError => error
          @operation = nil
          @saving = false
          @status = Text.get(:profile_failure, error: error.message)
          update_status_text
        end

        private

        def create_graphics
          create_viewport if respond_to?(:create_viewport, true)
          book = defined?(DungeonCritters::Online::BookUI)
          theme = book ? DungeonCritters::Online::BookUI : nil
          @base_ui = if book
                       theme.base(@viewport)
                     else
                       UI::GenericBase.new(@viewport, [], UI::GenericBase::DEFAULT_KEYS, hide_background_and_button: true)
                     end
          @window = if book
                      theme.window(@viewport, 16, 58, 288, 130)
                    else
                      UI::Window.new(@viewport, 16, 48, 288, 144)
                    end
          builder = @window.window_builder
          width = @window.width - builder[4] - builder[-2]
          if book
            theme.add_text(@base_ui, 0, 14, 320, 30, Text.get(:hub_profile), align: 1,
                           font: theme::FONT_HEADING, style: :heading)
            theme.decorate(@base_ui, 80, 46)
            theme.prepare_window(@window, font: theme::FONT_BODY)
            @alias_text = theme.add_text(@window, 0, 0, width, 20, '')
            @status_text = theme.add_text(@window, 0, 24, width, 50, '', font: theme::FONT_SMALL, style: :soft)
            theme.add_text(@window, 0, 82, width, 14, Text.get(:profile_controls),
                           font: theme::FONT_SMALL, style: :muted)
            theme.decorate(@base_ui, 276, 186, theme::SEAL)
          else
            @alias_text = @window.add_text(0, 0, width, 16, '')
            @status_text = @window.add_text(0, 24, width, 16, '')
            @window.add_text(0, 80, width, 16, Text.get(:profile_controls))
          end
        end

        def update_status_text
          return unless @status_text && @displayed_status != @status

          @status_text.multiline_text = @status
          @displayed_status = @status.dup
        end

        def submit_alias
          return unless @ready

          @saving = true
          @status = Text.get(:profile_saving)
          @operation = @client.request_async(
            method: :patch,
            path: '/v1/me/profile',
            body: { 'public_alias' => @alias_name }
          )
          @operation_kind = :update
        end

        def profile_error(response)
          code = JSON.parse(response.body.to_s).fetch('code')
          case code
          when 'alias_unavailable' then Text.get(:alias_taken)
          when 'alias_change_limited' then Text.get(:alias_limited)
          when 'email_unverified' then Text.get(:email_unverified)
          else Text.get(:profile_http_code, status: response.status, code: code)
          end
        rescue JSON::ParserError, KeyError
          Text.get(:profile_http, status: response.status)
        end
      end

      class CloudSaveScene < GamePlay::BaseCleanUpdate
        VISIBLE_ROWS = 4

        def initialize(client, slot, compatibility_id, allow_restore = false, local_only = false)
          super()
          @client = client
          @slot = slot
          @compatibility_id = compatibility_id
          @allow_restore = allow_restore
          @local_only = local_only
          @screen = CloudSaveHistoryScreen.new(client, slot)
          @status = initial_status
          @confirming_restore = false
          @visible_offset = 0
          @slot_candidates = nil
          @slot_list_operation = if !local_only && client.respond_to?(:slots_async)
                                   client.slots_async
                                 end
        rescue StandardError
          @slot_list_operation = nil
        end

        def update_inputs
          return true if @restore_operation
          return update_comparison_inputs if @comparison
          return close if Input.trigger?(:B) && !@confirming_restore
          return true if @local_only
          if Input.trigger?(:B) && @confirming_restore
            @screen.discard_download
            @confirming_restore = false
            @status = Text.get(:restore_cancelled)
            return false
          end
          return true if @confirming_restore && !Input.trigger?(:A)
          if !@confirming_restore && Input.trigger?(:X) &&
             CloudSaveRuntime.slot_status(@slot) == :conflict
            return open_comparison
          end
          return navigate_selection(-1) if Input.trigger?(:UP)
          return navigate_selection(1) if Input.trigger?(:DOWN)
          if @allow_restore && !@confirming_restore && TextInputControls.shift_pressed?
            return navigate_slot(-1) if Input.trigger?(:LEFT)
            return navigate_slot(1) if Input.trigger?(:RIGHT)
          end
          return navigate_page(-1) if Input.trigger?(:LEFT) && @screen.has_previous_page?
          return navigate_page(1) if Input.trigger?(:RIGHT) && @screen.has_next_page?
          if Input.trigger?(:A) && @screen.state == :error
            @status = ''
            return @screen.start_load
          end
          activate_selection if Input.trigger?(:A)

          true
        end

        def update_graphics
          @base_ui&.update_background_animation
          if @comparison
            update_comparison_graphics
            return
          end
          poll_slot_list
          @screen.update
          finish_restore if @restore_operation
          if @screen.downloaded_version && !@confirming_restore
            @confirming_restore = true
            @status = Text.get(:restore_replace_warning)
          end
          if @confirming_restore
            render_restore_warning
            return
          end
          if @status_text && @displayed_status != status_text
            @displayed_status = status_text
            @status_text.multiline_text = @displayed_status
          end
          @slot_status_text.text = Text.get(:slot_label, slot: @slot, status: slot_status_label) if @slot_status_text
          @row_texts&.each_with_index do |texts, index|
            version = @screen.versions[@visible_offset + index]
            texts[0].text = version ? version_text(version, @visible_offset + index) : ''
            texts[1].text = version ? version_details(version) : ''
          end
          if @controls_text
            @controls_text[0].text, @controls_text[1].text = controls_text
          end
        end

        private

        def render_restore_warning
          @displayed_status = nil
          @status_text.text = @status if @status_text
          @slot_status_text.text = Text.get(:restore_replace_slot, slot: @slot) if @slot_status_text
          warnings = %i[restore_backup_notice restore_marshal_notice restore_code_notice restore_trusted_notice]
          @row_texts&.each_with_index do |texts, index|
            texts[0].text = Text.get(warnings[index])
            texts[1].text = ''
          end
          if @controls_text
            @controls_text[0].text, @controls_text[1].text =
              @restore_operation ? ['', ''] : [Text.get(:restore_confirm), Text.get(:cancel)]
          end
        end

        def create_graphics
          create_viewport if respond_to?(:create_viewport, true)
          book = defined?(DungeonCritters::Online::BookUI)
          theme = book ? DungeonCritters::Online::BookUI : nil
          @base_ui = if book
                       theme.base(@viewport)
                     else
                       UI::GenericBase.new(@viewport, [], UI::GenericBase::DEFAULT_KEYS, hide_background_and_button: true)
                     end
          @window = if book
                      theme.window(@viewport, 8, 8, 304, 224)
                    else
                      UI::Window.new(@viewport, 8, 8, 304, 224)
                    end
          if book
            theme.prepare_window(@window, font: theme::FONT_BODY)
            content = theme_content_width(@window)
            @status_text = theme.add_text(@window, 0, 0, content, 24, '', font: theme::FONT_SEMI)
            theme.decorate(@window, [(content - 160) / 2, 0].max, 26)
            @slot_status_text = theme.add_text(@window, 0, 36, content, 14, '', font: theme::FONT_SMALL, style: :muted)
            @row_texts = VISIBLE_ROWS.times.map do |index|
              y = 54 + (index * 26)
              [
                theme.add_text(@window, 6, y, content - 12, 16, ''),
                theme.add_text(@window, 18, y + 17, content - 24, 13, '', font: theme::FONT_SMALL, style: :soft)
              ]
            end
            @controls_text = [
              theme.add_text(@window, 0, 172, content, 13, '', font: theme::FONT_SMALL, style: :muted),
              theme.add_text(@window, 0, 190, content, 13, '', font: theme::FONT_SMALL, style: :muted)
            ]
          else
            @status_text = @window.add_text(0, 0, 272, 16, '')
            @slot_status_text = @window.add_text(0, 34, 272, 16, '')
            @row_texts = VISIBLE_ROWS.times.map do |index|
              [
                @window.add_text(0, 52 + (index * 30), 272, 16, ''),
                @window.add_text(12, 66 + (index * 30), 260, 16, '')
              ]
            end
            @controls_text = [
              @window.add_text(0, 174, 272, 16, ''),
              @window.add_text(0, 190, 272, 16, '')
            ]
          end
          @comparison_window = if book
                                 theme.window(@viewport, 8, 8, 304, 224)
                               else
                                 UI::Window.new(@viewport, 8, 8, 304, 224)
                               end
          @comparison_window.visible = false
          if book
            theme.prepare_window(@comparison_window, font: theme::FONT_BODY)
            content = theme_content_width(@comparison_window)
            @comparison_title = theme.add_text(@comparison_window, 0, 0, content, 30, Text.get(:compare_title),
                                               font: theme::FONT_HEADING, style: :heading)
            theme.decorate(@comparison_window, [(content - 160) / 2, 0].max, 34)
            @comparison_local_label = theme.add_text(@comparison_window, 0, 44, content, 14,
                                                     Text.get(:compare_local), font: theme::FONT_SMALL, style: :muted)
            @comparison_local_texts = [62, 78, 94].map do |y|
              theme.add_text(@comparison_window, 0, y, content, 13, '', font: theme::FONT_SMALL, style: :soft)
            end
            @comparison_remote_label = theme.add_text(@comparison_window, 0, 112, content, 14,
                                                      Text.get(:compare_remote), font: theme::FONT_SMALL, style: :muted)
            @comparison_remote_texts = [130, 146, 162].map do |y|
              theme.add_text(@comparison_window, 0, y, content, 13, '', font: theme::FONT_SMALL, style: :soft)
            end
            @comparison_status = theme.add_text(@comparison_window, 0, 180, content, 13, '', font: theme::FONT_SMALL)
            @comparison_controls = theme.add_text(@comparison_window, 0, 194, content, 13, '',
                                                  font: theme::FONT_SMALL, style: :muted)
          else
            @comparison_title = @comparison_window.add_text(0, 0, 272, 16, Text.get(:compare_title))
            @comparison_local_label = @comparison_window.add_text(0, 22, 272, 16, Text.get(:compare_local))
            @comparison_local_texts = [38, 54, 70].map { |y| @comparison_window.add_text(0, y, 272, 16, '') }
            @comparison_remote_label = @comparison_window.add_text(0, 94, 272, 16, Text.get(:compare_remote))
            @comparison_remote_texts = [110, 126, 142].map { |y| @comparison_window.add_text(0, y, 272, 16, '') }
            @comparison_status = @comparison_window.add_text(0, 162, 272, 16, '')
            @comparison_controls = @comparison_window.add_text(0, 190, 272, 16, '')
          end
          @screen.start_load unless @local_only
        end

        def theme_content_width(window)
          builder = window.window_builder
          window.width - builder[4] - builder[-2]
        rescue StandardError
          window.width
        end

        def status_text
          return local_only_status if @local_only
          return Text.get(:history_error, error: @screen.error) if @screen.state == :error
          return Text.get(:history_loading) if @screen.state == :loading && @status.empty?
          return @status unless @status.empty?
          return Text.get(:history_empty) if @screen.versions.empty?

          Text.get(:history_title, slot: @slot)
        end

        def local_only_status
          return Text.get(:auth_unconfigured) unless GameAuthRuntime.configured?
          return Text.get(:cloud_unconfigured) unless CloudSaveRuntime.configured?
          if GameAuthRuntime.authenticated? && !GameAuthRuntime.email_verified?
            return Text.get(:hub_verify_required)
          end

          message = GameAuthRuntime.status_message
          message.to_s.empty? ? Text.get(:hub_login_required) : message
        end

        def slot_status_label
          {
            local: :slot_local, pending: :slot_pending, synced: :slot_synced,
            conflict: :slot_conflict, error: :slot_error
          }.fetch(scene_slot_status).then { |key| Text.get(key) }
        end

        def scene_slot_status
          CloudSaveRuntime.slot_status(@slot)
        rescue CloudSaveClient::ContractError, IOError, SystemCallError => error
          @status = Text.get(:cloud_pending_error, error: error.message)
          :error
        end

        def version_text(version, index)
          marker = index == @screen.selected_index ? '> ' : '  '
          parent = version['parent_version_id'] ? version['parent_version_id'][0, 8] : Text.get(:history_root)
          accepted_on = version['accepted_at'][0, 10]
          status = { 'accepted' => :history_accepted, 'conflict' => :history_conflict }.fetch(version['status'])
          "#{marker}#{Text.get(status)} #{accepted_on} p#{parent}"
        end

        def version_details(version)
          Text.get(:version_details, medals: version['medals'], species: version['species_caught'],
                   time: format_play_time(version['play_time_seconds']))
        end

        def format_play_time(seconds)
          hours, remainder = seconds.divmod(3_600)
          minutes, seconds = remainder.divmod(60)
          format('%02d:%02d:%02d', hours, minutes, seconds)
        end

        def controls_text
          return ['', Text.get(:back)] if @local_only
          return [Text.get(:restore_confirm), Text.get(:cancel)] if @confirming_restore

          navigation = [Text.get(:select_rows)]
          navigation << Text.get(:restore_slot_controls) if @allow_restore
          actions = if scene_slot_status == :conflict
                      [Text.get(:compare_open)]
                    else
                      [Text.get(@allow_restore && CloudSaveRuntime.remote_restore_enabled? ? :restore_action : :restore_disabled_action)]
                    end
          actions << Text.get(:back)
          actions.unshift(Text.get(:page_navigation)) if @screen.has_previous_page? || @screen.has_next_page?
          [navigation.join(' | '), actions.join(' | ')]
        end

        def activate_selection
          if @confirming_restore
            restore_selected_version
          elsif scene_slot_status == :conflict
            open_comparison
          elsif !@allow_restore
            @status = Text.get(:restore_title_only)
          elsif !CloudSaveRuntime.remote_restore_enabled?
            @status = Text.get(:restore_config_off)
          elsif @screen.selected_version
            @screen.download_selected
            @status = ''
          end
        end

        def initial_status
          return '' if @local_only
          return Text.get(:restore_title_only) unless @allow_restore
          return Text.get(:restore_config_off) unless CloudSaveRuntime.remote_restore_enabled?

          ''
        end

        def open_comparison
          local = CloudSaveRuntime.conflict_details(@slot)
          unless local
            @status = Text.get(:compare_failed, error: Text.get(:compare_unknown))
            return false
          end

          @comparison_local = local
          upload_id = local.fetch('upload_id')
          raise CloudSaveClient::ContractError, 'invalid local upload id' unless upload_id.is_a?(String) && !upload_id.empty?

          @comparison_fallback = local_comparison_version
          @comparison = CloudSaveConflictComparison.new(
            @client, @slot, local['conflict_version_id'], expected_local: local
          )
          @comparison.start_load
          @window.visible = false if @window
          @comparison_window.visible = true if @comparison_window
          false
        rescue StandardError => error
          @comparison = nil
          @status = Text.get(:compare_failed, error: error.message)
          false
        end

        def update_comparison_inputs
          if Input.trigger?(:B)
            close_comparison
          elsif Input.trigger?(:A) && @comparison.state == :error
            @comparison.start_load
          elsif Input.trigger?(:A) && @comparison.state == :ready
            expected_head = @comparison.remote_version&.fetch('version_id')
            resolved = CloudSaveRuntime.resolve_local_conflict(
              @slot, upload_id: @comparison_local.fetch('upload_id'),
              expected_head_known: true, expected_head_id: expected_head
            )
            close_comparison
            @status = resolved ? CloudSaveRuntime.status : Text.get(:compare_failed, error: Text.get(:compare_unknown))
          end
          false
        end

        def close_comparison
          @comparison.cancel
          @comparison = nil
          @window.visible = true if @window
          @comparison_window.visible = false if @comparison_window
          false
        end

        def update_comparison_graphics
          @comparison.update
          ready = @comparison.state == :ready
          local = @comparison.local_version || @comparison_fallback if ready
          @comparison_local_label.text = comparison_label(:compare_local, local)
          @comparison_remote_label.text = comparison_label(:compare_remote, ready ? @comparison.remote_version : nil)
          render_comparison_version(@comparison_local_texts, local) if @comparison_local_texts
          render_comparison_version(@comparison_remote_texts, ready ? @comparison.remote_version : nil) if
            @comparison_remote_texts
          @comparison_status.multiline_text = if @comparison.state == :error
                                               Text.get(:compare_failed, error: @comparison.error)
                                             elsif ready
                                               @comparison.remote_version ? '' : Text.get(:compare_empty)
                                             else
                                               Text.get(:compare_loading)
                                             end
          controls = if ready
                       :compare_use_local
                     elsif @comparison.state == :error
                       :compare_retry
                     else
                       :back
                     end
          @comparison_controls.text = Text.get(controls)
        end

        def comparison_label(key, version)
          id = version && version['version_id']
          id ? "#{Text.get(key)} ##{id[0, 8]}" : Text.get(key)
        end

        def local_comparison_version
          score = @comparison_local.fetch('score')
          {
            'status' => 'conflict', 'parent_version_id' => @comparison_local['parent_version_id'],
            'accepted_at' => nil, 'medals' => score.fetch('medals'),
            'species_caught' => score.fetch('species_caught'), 'play_time_seconds' => score.fetch('play_time_seconds'),
            'game_version' => @comparison_local.fetch('game_version'), 'psdk_version' => @comparison_local.fetch('psdk_version'),
            'compatibility_id' => @comparison_local.fetch('compatibility_id')
          }
        end

        def render_comparison_version(texts, version)
          unless version
            texts.each { |text| text.text = '' }
            return
          end

          parent = version['parent_version_id'] ? version['parent_version_id'][0, 8] : Text.get(:history_root)
          date = version['accepted_at'] ? version['accepted_at'][0, 10] : Text.get(:compare_unknown)
          status = version['status'] == 'conflict' ? :history_conflict : :history_accepted
          texts[0].text = "#{Text.get(status)} #{date} p#{parent}"
          texts[1].text = version_details(version)
          texts[2].text = Text.get(:compare_build, game: version['game_version'], psdk: version['psdk_version'],
                                   compat: version.fetch('compatibility_id')[0, 8])
        end

        def restore_selected_version
          @restore_authorization = GameAuthRuntime.authorization_headers
          unless @restore_authorization.is_a?(Hash) && !@restore_authorization['Authorization'].to_s.empty?
            raise CloudSaveRestorer::RestoreError, 'authenticated session required'
          end
          @restore_operation = @client.request_async(method: :get, path: '/v1/me/profile')
          @status = Text.get(:restore_checking)
        rescue CloudSaveRestorer::RestoreError, CloudSaveClient::SessionRequiredError,
               CloudSaveClient::TransportError, SystemCallError => error
          @restore_authorization = nil
          @status = Text.get(:restore_failure, error: error.message)
          @confirming_restore = false
          @screen.discard_download
        end

        def finish_restore
          finished = false
          response = @restore_operation.poll
          return unless response

          finished = true
          @restore_operation = nil
          raise CloudSaveRestorer::RestoreError, "profile HTTP #{response.status}" unless response.status.to_i.between?(200, 299)
          unless GameAuthRuntime.authorization_headers == @restore_authorization
            raise CloudSaveRestorer::RestoreError, 'session changed during restore'
          end
          account_id = JSON.parse(response.body.to_s).fetch('user_id')
          CloudSaveRuntime.restore_version(@screen.downloaded_version, slot: @slot,
                                           account_id: account_id)
          @status = Text.get(:restore_success, slot: @slot)
        rescue CloudSaveRestorer::RestoreError, CloudSaveClient::ContractError, JSON::ParserError, KeyError, IOError,
               SystemCallError, SocketError, Timeout::Error, OpenSSL::SSL::SSLError => error
          finished = true
          @restore_operation = nil
          @status = Text.get(:restore_failure, error: error.message)
        ensure
          if finished
            @restore_authorization = nil
            @confirming_restore = false
            @screen.discard_download
          end
        end

        def navigate_slot(delta)
          candidates = @slot_candidates
          if candidates.nil? || candidates.empty?
            slot = (@slot + delta).clamp(1, CloudSaveRuntime.maximum_restore_slot)
            return false if slot == @slot

            switch_slot(slot)
            return false
          end

          current = candidates.index(@slot)
          index = if current
                    (current + delta).clamp(0, candidates.length - 1)
                  else
                    delta.positive? ? 0 : candidates.length - 1
                  end
          slot = candidates[index]
          return false if slot == @slot

          switch_slot(slot)
          false
        end

        def switch_slot(slot)
          @screen.cancel
          @slot = slot
          @screen = CloudSaveHistoryScreen.new(@client, slot)
          @visible_offset = 0
          @status = ''
          @screen.start_load
        end

        def poll_slot_list
          return unless @slot_list_operation

          response = @slot_list_operation.poll
          return unless response

          @slot_list_operation = nil
          return unless response.status.to_i.between?(200, 299)

          items = CloudSaveClient.validate_slots(JSON.parse(response.body.to_s))
          @slot_candidates = items.map { |item| item.fetch('slot') }.sort
          return if @slot_candidates.empty? || @slot_candidates.include?(@slot)
          return if @confirming_restore || @comparison

          switch_slot(@slot_candidates.first)
        rescue StandardError
          @slot_candidates = nil
        end

        def navigate_selection(delta)
          return false unless @screen.state == :ready

          @screen.select(delta)
          maximum = [@screen.versions.length - VISIBLE_ROWS, 0].max
          @visible_offset = @screen.selected_index.clamp(0, maximum)
          false
        end

        def navigate_page(direction)
          moved = direction.negative? ? @screen.previous_page : @screen.next_page
          @visible_offset = 0 if moved
          @status = ''
          moved
        end

        def close
          @slot_list_operation&.cancel if @slot_list_operation&.respond_to?(:cancel)
          @screen.cancel
          @running = false
          false
        end
      end

      class OnlineHubScene < GamePlay::BaseCleanUpdate
        def initialize
          super
          @options = []
          @selected_index = 0
          refresh_options
        end

        def update_inputs
          return close if Input.trigger?(:B)
          return move_selection(-1) if Input.trigger?(:UP)
          return move_selection(1) if Input.trigger?(:DOWN)
          open_selected_option if Input.trigger?(:A)

          true
        end

        def update_graphics
          @base_ui&.update_background_animation
          refresh_options
          if @status_text && @displayed_status != hub_status
            @displayed_status = hub_status
            @status_text.multiline_text = @displayed_status
          end
          book = defined?(DungeonCritters::Online::BookUI)
          @option_texts&.each_with_index do |text, index|
            option = @options[index]
            if book
              text.text = option ? "#{DungeonCritters::Online::BookUI.roman(index + 1)}.  #{option[:label]}" : ''
              DungeonCritters::Online::BookUI.paint(text, index == @selected_index ? :rubric : :ink)
            else
              marker = index == @selected_index ? '> ' : '  '
              text.text = option ? "#{marker}#{option[:label]}" : ''
            end
          end
          if book && @choice_ribbon
            DungeonCritters::Online::BookUI.move(@choice_ribbon, 2, 94 + (@selected_index * 26))
          end
        end

        private

        def create_graphics
          create_viewport if respond_to?(:create_viewport, true)
          book = defined?(DungeonCritters::Online::BookUI)
          theme = book ? DungeonCritters::Online::BookUI : nil
          @base_ui = if book
                       theme.base(@viewport)
                     else
                       UI::GenericBase.new(@viewport, [], UI::GenericBase::DEFAULT_KEYS, hide_background_and_button: true)
                     end
          @window = if book
                      theme.window(@viewport, 8, 8, 304, 224)
                    else
                      UI::Window.new(@viewport, 8, 8, 304, 224)
                    end
          builder = @window.window_builder
          width = @window.width - builder[4] - builder[-2]
          if book
            theme.prepare_window(@window, font: theme::FONT_BODY)
            @title_text = theme.add_text(@window, 0, 0, width, 30, Text.get(:hub_title),
                                         font: theme::FONT_HEADING, style: :heading)
            theme.decorate(@window, [(width - 160) / 2, 0].max, 34)
            @status_text = theme.add_text(@window, 0, 50, width, 36, '', font: theme::FONT_SMALL, style: :muted)
            @option_texts = 4.times.map do |index|
              theme.add_text(@window, 16, 94 + (index * 26), width - 16, 20, '')
            end
            @choice_ribbon = theme.decorate(@window, 2, 94, theme::RIBBON)
            @controls_text = theme.add_text(@window, 0, 190, width, 14, Text.get(:hub_controls),
                                            font: theme::FONT_SMALL, style: :muted)
          else
            @title_text = @window.add_text(0, 0, width, 16, Text.get(:hub_title))
            @status_text = @window.add_text(0, 24, width, 16, '')
            @option_texts = 4.times.map do |index|
              @window.add_text(0, 76 + (index * 24), width, 16, '')
            end
            @controls_text = @window.add_text(0, 186, width, 16, Text.get(:hub_controls))
          end
        end

        def refresh_options
          options = [{ label: Text.get(:hub_account), action: :account }]
          if authenticated?
            if CloudSaveRuntime.configured?
              options << { label: Text.get(:hub_history), action: :cloud_saves }
            end
            if CloudSaveRuntime.api_available?
              options << { label: Text.get(:hub_profile), action: :profile }
            end
          end
          if defined?(LeaderboardMenuEntry) && LeaderboardMenuEntry.transport &&
             defined?(LeaderboardScene)
            options << { label: Text.get(:hub_ranking), action: :leaderboard }
          end
          @options = options
          @selected_index = @selected_index.clamp(0, [@options.length - 1, 0].max)
        end

        def hub_status
          if GameAuthRuntime.configured? && GameAuthRuntime.status_message
            return GameAuthRuntime.status_message
          end
          if GameAuthRuntime.configured? && GameAuthRuntime.authenticated? && !GameAuthRuntime.email_verified?
            return Text.get(:hub_verify_required)
          end
          return Text.get(:hub_login_required) unless authenticated?
          return Text.get(:cloud_status, status: CloudSaveRuntime.status, hint: '') if CloudSaveRuntime.api_available?

          Text.get(:hub_public)
        end

        def authenticated?
          GameAuthRuntime.configured? && GameAuthRuntime.authenticated? && GameAuthRuntime.email_verified?
        end

        def move_selection(delta)
          @selected_index = (@selected_index + delta).clamp(0, @options.length - 1)
          false
        end

        def open_selected_option
          case @options[@selected_index][:action]
          when :account
            call_scene(GameAuthScene)
          when :cloud_saves
            call_scene(
              CloudSaveScene,
              CloudSaveRuntime.client,
              CloudSaveRuntime.local_slot,
              CloudSaveRuntime.compatibility_id,
              true
            )
          when :profile
            call_scene(PublicProfileScene, CloudSaveRuntime.client)
          when :leaderboard
            call_scene(LeaderboardScene, LeaderboardMenuEntry.transport)
          end
          refresh_options
          false
        end

        def close
          @running = false
          false
        end
      end
    end

    if defined?(UI::TitleControls)
      module OnlineTitleControls
        attr_reader :online_bg

        def initialize(viewport)
          super
          @online_bg = add_sprite(160, 216, 'shader_bg')
          @online_bg.ox = @online_bg.width / 2
          @online_bg.shader = @shader
          if defined?(DungeonCritters::Online::BookUI)
            theme = DungeonCritters::Online::BookUI
            label = nil
            with_font(theme::FONT_HEADING) do
              label = add_text(160, 214, 0, 28, DungeonCritters::Online::Text.get(:hub_title), 1, 1, color: theme::COLOR_IDS[:light])
            end
            theme.paint(label, :light)
          else
            add_text(160, 218, 0, 24, DungeonCritters::Online::Text.get(:hub_title), 1, 1, color: 9)
          end
          @online_bg.visible = false
        end

        def index=(index)
          super
          @online_bg.visible = index == 2 if @online_bg
        end

        # Style the engine Play/Credits labels with the book fonts. The labels
        # themselves stay localized: Play comes from PSDK's own text file and
        # Credits comes from the project CSV catalogue (title_credits).
        def create_play_text
          theme = book_title_theme
          return super unless theme

          @font_id = theme::FONT_HEADING
          add_text(160, 163, 0, 28, text_get(32, 77).capitalize, 1, 1,
                   color: theme::COLOR_IDS[:light])
        end

        def create_credit_text
          theme = book_title_theme
          return super unless theme

          @font_id = theme::FONT_HEADING
          add_text(160, 188, 0, 28, DungeonCritters::Online::Text.get(:title_credits), 1, 1,
                   color: theme::COLOR_IDS[:light])
        end

        private

        def book_title_theme
          defined?(DungeonCritters::Online::BookUI) ? DungeonCritters::Online::BookUI : nil
        end
      end
      UI::TitleControls.prepend(OnlineTitleControls) unless UI::TitleControls.ancestors.include?(OnlineTitleControls)
    end

    if defined?(Scene_Title)
      module OnlineTitleSceneEntry
        def update_mouse(moved)
          return unless @title_controls

          buttons = [@title_controls.play_bg, @title_controls.credit_bg, @title_controls.online_bg]
          hovered_index = buttons.index(&:mouse_in?)
          return unless hovered_index

          if moved
            if @title_controls.index != hovered_index
              play_cursor_se
              @title_controls.index = hovered_index
            end
          elsif Mouse.trigger?(:LEFT)
            @title_controls.index = hovered_index
            action_a
          end
        end

        private

        def action_a
          return call_scene(DungeonCritters::Online::OnlineHubScene) if @title_controls.index == 2

          super
        end

        def action_down
          if @title_controls.index == 1
            play_cursor_se
            @title_controls.index = 2
          elsif @title_controls.index == 2
            play_buzzer_se
          else
            super
          end
        end

        def action_up
          if @title_controls.index == 2
            play_cursor_se
            @title_controls.index = 1
          else
            super
          end
        end
      end
      Scene_Title.prepend(OnlineTitleSceneEntry) unless Scene_Title.ancestors.include?(OnlineTitleSceneEntry)
    end
  end
end
