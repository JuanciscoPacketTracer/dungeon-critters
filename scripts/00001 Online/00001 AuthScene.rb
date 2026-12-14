# frozen_string_literal: true

module DungeonCritters
  module Online
    module TextInputControls
      def self.shift_pressed?
        Input::Keyboard.press?(Input::Keyboard::LShift) || Input::Keyboard.press?(Input::Keyboard::RShift)
      end
    end

    class LoginForm
      attr_reader :email, :password, :password_confirmation, :field

      def initialize
        @email = +''
        @password = +''
        @password_confirmation = +''
        @field = :email
        @submitted = false
      end

      def input(text, confirmation_required: false)
        text.each_char do |char|
          case char.ord
          when 8
            current_value.chop!
          when 10, 13
            advance(confirmation_required)
          else
            current_value << char if char.ord >= 32
          end
        end
      end

      def toggle_field(confirmation_required: false)
        fields = confirmation_required ? %i[email password password_confirmation] : %i[email password]
        current_index = fields.index(@field)
        @field = fields[((current_index || -1) + 1) % fields.length]
      end

      def reset_field
        @field = :email
      end

      def submit?
        @submitted
      end

      def clear_submit
        @submitted = false
      end

      def valid?
        !@email.empty? && !@password.empty?
      end

      def passwords_match?
        @password == @password_confirmation
      end

      def masked_password
        '*' * @password.length
      end

      def masked_password_confirmation
        '*' * @password_confirmation.length
      end

      def inspect
        "#<#{self.class} field=#{@field.inspect} email=#{@email.inspect}>"
      end

      def clear_password
        @password.clear
        @password_confirmation.clear
      end

      private

      def advance(confirmation_required)
        case @field
        when :email
          @field = :password
        when :password
          if confirmation_required
            @field = :password_confirmation
          else
            @submitted = true
          end
        else
          @submitted = true
        end
      end

      def current_value
        case @field
        when :email then @email
        when :password_confirmation then @password_confirmation
        else @password
        end
      end
    end

    class RecoveryForm
      attr_reader :email, :code

      def initialize(email)
        @email = email.dup
        @code = +''
        @submitted = false
      end

      def input(text, field)
        text.each_char do |char|
          case char.ord
          when 8 then value(field).chop!
          when 10, 13 then @submitted = true
          when 22
            clipboard = Yuki.get_clipboard
            return false unless clipboard.is_a?(String)

            append(clipboard, field)
          else
            append(char, field)
          end
        end
        true
      end

      def submit?
        @submitted
      end

      def clear_submit
        @submitted = false
      end

      def clear_code
        @code.clear
      end

      def inspect
        "#<#{self.class}>"
      end

      private

      def value(field)
        field == :recovery_email ? @email : @code
      end

      def append(text, field)
        target = value(field)
        limit = field == :recovery_email ? 254 : 43
        text.each_char do |char|
          next unless field == :recovery_email ? char.ord >= 32 && char.ord < 127 : char.match?(/[A-Za-z0-9_-]/)
          break if target.length >= limit

          target << char
        end
      end
    end

    if defined?(GamePlay::BaseCleanUpdate)
      class GameAuthScene < GamePlay::BaseCleanUpdate
        def initialize
          super
          @form = LoginForm.new
          @configured = GameAuthRuntime.configured?
          @status = configuration_status
          @restricted_session_seen = @configured && GameAuthRuntime.authenticated? && !GameAuthRuntime.email_verified?
          @mode = if !@configured
                     :configuration
                   elsif GameAuthRuntime.authenticated? && GameAuthRuntime.email_verified?
                     @status = Text.get(:session_restored)
                     :logout
                   elsif GameAuthRuntime.authenticated?
                     @status = Text.get(:unverified_session_notice)
                     :resend
                   else
                     :login
                   end
          @operation_pending = false
          @f2_pressed = false
          @f3_pressed = false
          @f4_pressed = false
        end

        def update
          result = super
          GameAuthRuntime.update
          CloudSaveRuntime.update if defined?(CloudSaveRuntime)
          result
        end

        def update_inputs
          f2_pressed = Input::Keyboard.press?(Input::Keyboard::F2)
          f2_triggered = f2_pressed && !@f2_pressed
          @f2_pressed = f2_pressed
          f3_pressed = Input::Keyboard.press?(Input::Keyboard::F3)
          f3_triggered = f3_pressed && !@f3_pressed
          @f3_pressed = f3_pressed
          f4_pressed = Input::Keyboard.press?(Input::Keyboard::F4)
          f4_triggered = f4_pressed && !@f4_pressed
          @f4_pressed = f4_pressed
          if (text = Input.get_text)
            Input.clear
            if text.include?("\e")
              cancel
              return false
            end
            if @mode == :logout
              start_logout if text.include?("\r") || text.include?("\n")
              return false
            end
            @form.input(text, confirmation_required: @mode == :register) if %i[login register resend].include?(@mode) && !@operation_pending
            if %i[recovery_email recovery_token].include?(@mode) && !@operation_pending
              @status = Text.get(:recovery_clipboard_empty) unless @recovery_form.input(text, @mode)
            end
          end
          if Input.trigger?(:B) && !TextInputControls.shift_pressed?
            cancel
            return false
          end
          if Input.trigger?(:X) && defined?(CloudSaveRuntime) && CloudSaveRuntime.configured?
            CloudSaveRuntime.retry_pending
          end
          if !@operation_pending && @configured && @mode != :logout && f4_triggered
            if GameAuthRuntime.authenticated? && !GameAuthRuntime.email_verified?
              @mode = :logout
              @status = Text.get(:unverified_logout_notice)
            else
              toggle_recovery
            end
          end
          if %i[login register resend].include?(@mode)
            if !@operation_pending && (f2_triggered || (Input.trigger?(:Y) && !TextInputControls.shift_pressed?))
              toggle_mode
            end
            toggle_resend if !@operation_pending && f3_triggered
            @form.toggle_field(confirmation_required: @mode == :register) if Input.trigger?(:UP) || Input.trigger?(:DOWN)
            if @form.submit?
              case @mode
              when :register then submit_registration
              when :resend then submit_resend
              else submit_login
              end
            end
          elsif @mode == :logout && Input.trigger?(:A)
            start_logout
          elsif %i[recovery_email recovery_token].include?(@mode) && @recovery_form.submit?
            @mode == :recovery_email ? submit_recovery_request : submit_recovery_token
          end
          true
        end

        def update_graphics
          @base_ui&.update_background_animation
          restricted_session = @configured && GameAuthRuntime.authenticated? && !GameAuthRuntime.email_verified?
          if @configured && @mode == :logout && GameAuthRuntime.requires_login? && !@operation_pending
            @mode = :login
            @status = GameAuthRuntime.status_message.to_s
          elsif @configured && @mode != :logout && !@operation_pending &&
                GameAuthRuntime.authenticated? && GameAuthRuntime.email_verified?
            @mode = :logout
            @status = Text.get(:session_restored)
            @form.clear_password
          elsif restricted_session && !@restricted_session_seen && !@operation_pending
            @mode = :resend
            @status = Text.get(:unverified_session_notice)
            @form.clear_password
          end
          @restricted_session_seen = restricted_session unless @operation_pending
          recovery = %i[recovery_email recovery_token].include?(@mode)
          @email_text.text = Text.get(:email_field, email: recovery ? @recovery_form.email : @form.email) if @email_text
          if @password_text
            @password_text.text = if @mode == :recovery_token
                                    Text.get(:recovery_code_field, code: '*' * [@recovery_form.code.length, 24].min)
                                  elsif recovery
                                    ''
                                  elsif @mode == :register && @form.field == :password_confirmation
                                    Text.get(:confirm_password_field, password: @form.masked_password_confirmation)
                                  else
                                    Text.get(:password_field, password: @form.masked_password)
                                  end
          end
          if @mode_text
            mode_key = {
              register: :register_mode, login: :login_mode, resend: :resend_mode,
              logout: :logout_mode,
              recovery_email: :recovery_email_mode, recovery_token: :recovery_token_mode
            }.fetch(@mode, :login_mode)
            @mode_text.text = Text.get(mode_key)
          end
          logout = @mode == :logout
          @email_text.visible = !logout if @email_text&.respond_to?(:visible=)
          @password_text.visible = !logout if @password_text&.respond_to?(:visible=)
          if @controls_text
            @controls_text.text = logout ? Text.get(:logout_controls) : Text.get(:input_controls)
          end
          if @status_text && @displayed_status != @status
            @status_text.multiline_text = @status
            @displayed_status = @status.dup
          end
          if @cloud_status_text && defined?(CloudSaveRuntime) && CloudSaveRuntime.api_available?
            retry_hint = CloudSaveRuntime.configured? ? Text.get(:cloud_retry) : ''
            cloud_status = Text.get(:cloud_status, status: CloudSaveRuntime.status, hint: retry_hint)
            if @displayed_cloud_status != cloud_status
              @cloud_status_text.multiline_text = cloud_status
              @displayed_cloud_status = cloud_status
            end
          end
        end

        def configuration_status
          return GameAuthRuntime.configuration_message unless @configured

          GameAuthRuntime.status_message.to_s
        end

        private

        def create_graphics
          create_viewport
          book = defined?(DungeonCritters::Online::BookUI)
          @base_ui = if book
                       DungeonCritters::Online::BookUI.base(@viewport)
                     else
                       UI::GenericBase.new(@viewport, [], UI::GenericBase::DEFAULT_KEYS, hide_background_and_button: true)
                     end
          @window = if book
                      DungeonCritters::Online::BookUI.window(@viewport, 16, 12, 288, 216)
                    else
                      UI::Window.new(@viewport, 16, 12, 288, 216)
                    end
          builder = @window.window_builder
          width = @window.width - builder[4] - builder[-2]
          if book
            theme = DungeonCritters::Online::BookUI
            theme.prepare_window(@window, font: theme::FONT_BODY)
            @mode_text = theme.add_text(@window, 0, 0, width, 30, '', font: theme::FONT_HEADING,
                                        style: :heading) if @configured
            theme.decorate(@window, [(width - 160) / 2, 0].max, 34)
            @email_text = theme.add_text(@window, 0, 54, width, 18, '')
            @password_text = theme.add_text(@window, 0, 78, width, 18, '')
            @status_text = theme.add_text(@window, 0, 104, width, 40, '')
            @cloud_status_text = theme.add_text(@window, 0, 150, width, 32, '', font: theme::FONT_SMALL,
                                                style: :muted)
            @controls_text = theme.add_text(@window, 0, 186, width, 13, Text.get(:input_controls),
                                            font: theme::FONT_SMALL, style: :muted)
            theme.decorate(@window, width - 24, 150, theme::SEAL)
          else
            @mode_text = @window.add_text(0, 0, width, 16, '') if @configured
            @email_text = @window.add_text(0, 22, width, 16, '')
            @password_text = @window.add_text(0, 44, width, 16, '')
            @status_text = @window.add_text(0, 68, width, 16, '')
            @cloud_status_text = @window.add_text(0, 120, width, 16, '')
            @controls_text = @window.add_text(0, 172, width, 16, Text.get(:input_controls))
          end
        end

        def toggle_mode
          @mode = @mode == :login ? :register : :login
          @form.clear_password
          @form.clear_submit
          @form.reset_field
          @status = Text.get(@mode == :register ? :password_requirement : :enter_credentials)
        end

        def toggle_resend
          @mode = @mode == :resend ? :login : :resend
          @form.clear_password
          @form.clear_submit
          @form.reset_field
          @status = Text.get(@mode == :resend ? :resend_prompt : :enter_credentials)
        end

        def toggle_recovery
          @form.clear_password
          @form.clear_submit
          case @mode
          when :recovery_email
            @mode = :recovery_token
          when :recovery_token
            @recovery_form.clear_code
            @mode = :login
          else
            @recovery_form = RecoveryForm.new(@form.email)
            @mode = :recovery_email
          end
          @recovery_form.clear_submit
          @status = Text.get({ recovery_email: :recovery_email_prompt, recovery_token: :recovery_token_prompt,
                               login: :enter_credentials }.fetch(@mode))
        end

        def submit_recovery_request
          @recovery_form.clear_submit
          if @recovery_form.email.empty?
            @status = Text.get(:recovery_email_prompt)
            return
          end

          @operation_pending = true
          @status = Text.get(:recovery_sending)
          GameAuthRuntime.request_recovery(email: @recovery_form.email.dup) do |result|
            @operation_pending = false
            @mode = :recovery_token if result.success?
            @status = if result.success?
                        Text.get(:recovery_request_accepted)
                      elsif result.cancelled?
                        Text.get(:operation_cancelled)
                      elsif result.error.status == 429
                        Text.get(:auth_attempt_limited)
                      elsif result.error.status == 503
                        Text.get(:auth_service_unavailable)
                      else
                        Text.get(:recovery_request_failed)
                      end
          end
        end

        def submit_recovery_token
          @recovery_form.clear_submit
          unless @recovery_form.code.match?(/\A[A-Za-z0-9_-]{43}\z/)
            @status = Text.get(:recovery_token_prompt)
            return
          end

          token = @recovery_form.code.dup
          @recovery_form.clear_code
          @operation_pending = true
          @status = Text.get(:recovery_checking)
          GameAuthRuntime.recover(token: token) do |result|
            @operation_pending = false
            @status = if result.success?
                        Text.get(:logged_in)
                      elsif result.cancelled?
                        Text.get(:operation_cancelled)
                      elsif result.error.status == 429
                        Text.get(:auth_attempt_limited)
                      elsif result.error.status == 503
                        Text.get(:auth_service_unavailable)
                      elsif result.error.status == 401
                        Text.get(:recovery_invalid)
                      else
                        Text.get(:recovery_uncertain)
                      end
            @running = false if result.success?
          end
        end

        def submit_resend
          @form.clear_submit
          return if @operation_pending
          unless @form.valid?
            @status = Text.get(:resend_prompt)
            return
          end

          email = @form.email.dup
          password = @form.password.dup
          @form.clear_password
          @operation_pending = true
          @status = Text.get(:resend_sending)
          GameAuthRuntime.resend_verification(email: email, password: password) do |result|
            @operation_pending = false
            @status = if result.success?
                        @mode = :login
                        Text.get(:resend_sent)
                      elsif result.cancelled?
                        Text.get(:operation_cancelled)
                      elsif result.error.status == 429
                        Text.get(:auth_attempt_limited)
                      elsif result.error.status == 503
                        Text.get(:auth_service_unavailable)
                      elsif result.error.status == 401
                        Text.get(:resend_credentials)
                      else
                        Text.get(:resend_failed)
                      end
          end
        end

        def submit_registration
          @form.clear_submit
          return if @operation_pending
          unless @form.valid? && @form.password.length >= 12
            @status = Text.get(:invalid_registration)
            return
          end

          unless @form.passwords_match?
            @status = Text.get(:password_mismatch)
            return
          end

          email = @form.email.dup
          password = @form.password.dup
          @form.clear_password
          @operation_pending = true
          @status = Text.get(:creating_account)
          GameAuthRuntime.register(email: email, password: password) do |result|
            @operation_pending = false
            if result.success?
              @mode = :login
              @status = Text.get(:registration_verify)
            elsif result.cancelled?
              @status = Text.get(:registration_cancelled)
            elsif result.error.status == 409
              @status = Text.get(:registration_conflict)
            else
              @status = Text.get(:registration_unknown)
            end
          end
        end

        def submit_login
          @form.clear_submit
          return if @operation_pending || !@form.valid?

          email = @form.email.dup
          password = @form.password.dup
          @form.clear_password
          @operation_pending = true
          @status = Text.get(:logging_in)
          GameAuthRuntime.login(email: email, password: password) do |result|
            @operation_pending = false
            @status = if result.success? && GameAuthRuntime.email_verified?
                        Text.get(:logged_in)
                      elsif result.success?
                        @mode = :resend
                        Text.get(:unverified_session_notice)
                      elsif result.cancelled?
                        Text.get(:operation_cancelled)
                      elsif result.error.status == 429
                        Text.get(:auth_attempt_limited)
                      elsif result.error.status == 503
                        Text.get(:auth_service_unavailable)
                      else
                        Text.get(:login_failed)
                      end
            @running = false if result.success? && GameAuthRuntime.email_verified?
          end
        end

        def start_logout
          return if @operation_pending

          @operation_pending = true
          @status = Text.get(:logging_out)
          GameAuthRuntime.logout do |result|
            @operation_pending = false
            @status = Text.get(result.success? ? :logged_out : :logout_failed)
            @running = false if result.success?
          end
        end

        def cancel
          GameAuthRuntime.cancel_pending_operations if @operation_pending && GameAuthRuntime.configured?
          @form.clear_password
          @recovery_form&.clear_code
          @running = false
        end
      end
    end

    if defined?(::Scene_Map) && defined?(GameAuthScene)
      GameAuthRuntime.install_scene_map_hook
      ::Scene_Map.add_call_scene(:call_game_auth) { Input.trigger?(:START) }

      class ::Scene_Map
        def call_game_auth
          call_scene(DungeonCritters::Online::GameAuthScene)
        end
      end
    end
  end
end
