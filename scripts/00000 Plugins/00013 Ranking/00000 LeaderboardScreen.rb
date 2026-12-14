# frozen_string_literal: true

require 'json'
require 'time'
require 'uri'

module DungeonCritters
  module Online
    class LeaderboardScreen
      PAGE_SIZE = 20
      ENTRY_FIELDS = %w[position alias medals species_caught play_time_seconds accepted_at is_self].freeze
      OPTIONAL_ENTRY_FIELDS = %w[party].freeze
      PARTY_FIELDS = %w[species_id form female shiny egg].freeze
      MAX_PARTY_SIZE = 6

      attr_reader :state, :rows, :error, :next_cursor

      def initialize(transport, authorization_headers: -> { {} })
        @transport = transport
        @authorization_headers = authorization_headers
        @state = :idle
        @rows = []
        @cursor_history = [nil]
        @page_index = 0
        @next_cursor = nil
        @operation = nil
        @error = nil
      end

      def start_load
        return false if @state == :loading

        @cursor_history = [nil]
        @page_index = 0
        request_page(nil)
      end

      def update
        return false unless @state == :loading && @operation

        response = @operation.poll
        return false unless response

        @operation = nil
        consume_response(response)
        true
      rescue StandardError => error
        @operation = nil
        @rows = []
        @next_cursor = nil
        @error = Text.get(:rank_query_error, error: error.message)
        @state = :error
        true
      end

      def cancel
        @operation.cancel if @operation&.respond_to?(:cancel)
        @operation = nil
        @rows = []
        @next_cursor = nil
        @error = nil
        @state = :idle
        true
      end

      def next_page
        return false unless has_next_page?

        @page_index += 1
        @cursor_history[@page_index] = @next_cursor
        request_page(@next_cursor)
      end

      def previous_page
        return false unless has_previous_page?

        @page_index -= 1
        request_page(@cursor_history[@page_index])
      end

      def has_next_page?
        @state == :ready && !@next_cursor.nil?
      end

      def has_previous_page?
        @state == :ready && @page_index.positive?
      end

      def loading?
        @state == :loading
      end

      def ready?
        @state == :ready
      end

      def error?
        @state == :error
      end

      private

      def request_page(cursor)
        @rows = []
        @error = nil
        @next_cursor = nil
        @state = :loading
        query = { 'limit' => PAGE_SIZE, 'include_party' => 1 }
        query['before'] = cursor unless cursor.nil?
        @operation = @transport.request_async(
          method: :get,
          path: "/v1/leaderboard?#{URI.encode_www_form(query)}",
          headers: @authorization_headers.call.merge('Accept' => 'application/json')
        )
        true
      end

      def consume_response(response)
        status = response.status.to_i
        unless status.between?(200, 299)
          raise ApiResponseError, "HTTP #{status}"
        end

        document = JSON.parse(response.body.to_s)
        require_exact_keys(document, %w[items next_cursor], 'ranking response')
        raise ContractError, 'items must be an array' unless document['items'].is_a?(Array)
        cursor = document['next_cursor']
        raise ContractError, 'next_cursor must be a string or null' unless cursor.nil? || cursor.is_a?(String)

        rows = document['items'].map { |item| normalize_entry(item) }
        @rows = rows
        @next_cursor = cursor
        @state = :ready
      end

      def normalize_entry(entry)
        require_entry_keys(entry)
        integer_fields = %w[position medals species_caught play_time_seconds]
        integer_fields.each do |field|
          value = entry[field]
          raise ContractError, "#{field} must be a non-negative integer" unless value.is_a?(Integer) && value >= 0
        end
        raise ContractError, 'position must be positive' unless entry['position'].positive?
        raise ContractError, 'alias must be a string' unless entry['alias'].is_a?(String)
        raise ContractError, 'is_self must be a boolean' unless [true, false].include?(entry['is_self'])
        raise ContractError, 'accepted_at must be a timestamp' unless entry['accepted_at'].is_a?(String)

        Time.iso8601(entry['accepted_at'])
        {
          position: entry['position'],
          alias: entry['alias'],
          medals: entry['medals'],
          species_caught: entry['species_caught'],
          play_time: format_play_time(entry['play_time_seconds']),
          accepted_at: entry['accepted_at'],
          is_self: entry['is_self'],
          party: normalize_party(entry['party'])
        }
      rescue ArgumentError
        raise ContractError, 'accepted_at must be a timestamp'
      end

      def normalize_party(value)
        return [] if value.nil?
        raise ContractError, 'party must be an array' unless value.is_a?(Array)
        raise ContractError, 'party has too many members' if value.length > MAX_PARTY_SIZE

        value.map do |member|
          raise ContractError, 'party member must be an object' unless member.is_a?(Hash)
          unless member.keys.sort == PARTY_FIELDS.sort
            raise ContractError, 'party member has unknown or missing fields'
          end

          species_id = member.fetch('species_id')
          form = member.fetch('form')
          unless species_id.is_a?(Integer) && species_id.between?(0, 100_000) &&
                 form.is_a?(Integer) && form.between?(0, 99)
            raise ContractError, 'party member has an invalid species or form'
          end
          %w[female shiny egg].each do |field|
            raise ContractError, "party member has an invalid #{field}" unless [true, false].include?(member.fetch(field))
          end
          member.transform_keys(&:to_s)
        end
      end

      def require_entry_keys(entry)
        raise ContractError, 'leaderboard entry must be an object' unless entry.is_a?(Hash)

        unknown = entry.keys - (ENTRY_FIELDS + OPTIONAL_ENTRY_FIELDS)
        missing = ENTRY_FIELDS - entry.keys
        details = []
        details << "unknown fields: #{unknown.sort.join(', ')}" unless unknown.empty?
        details << "missing fields: #{missing.sort.join(', ')}" unless missing.empty?
        raise ContractError, details.join('; ') unless details.empty?
      end

      def format_play_time(seconds)
        hours, remainder = seconds.divmod(3_600)
        minutes, seconds = remainder.divmod(60)
        format('%02d:%02d:%02d', hours, minutes, seconds)
      end

      def require_exact_keys(value, expected, label)
        raise ContractError, "#{label} must be an object" unless value.is_a?(Hash)

        unknown = value.keys - expected
        missing = expected - value.keys
        details = []
        details << "unknown fields: #{unknown.sort.join(', ')}" unless unknown.empty?
        details << "missing fields: #{missing.sort.join(', ')}" unless missing.empty?
        raise ContractError, details.join('; ') unless details.empty?
      end

      class ApiResponseError < StandardError; end
      class ContractError < StandardError; end
    end

    # Six small animated critter icons for one leaderboard row.
    #
    # The source assets are 64x32 sheets (two 32x32 frames). They are drawn at
    # half size so six icons fit in a 304px-wide book row.
    class PartyIconStrip
      FRAME_TICKS = 24
      MAX_ICONS = LeaderboardScreen::MAX_PARTY_SIZE

      # Headless tests do not load the PSDK graphics stack.
      class NullSprite
        attr_accessor :visible

        def initialize(*_args); end

        def zoom_x=(_value); end

        def zoom_y=(_value); end

        def bitmap=(_value); end

        def nb_x=(_value); end

        def sx=(_value); end

        def set_position(*_args); end

        def dispose; end
      end

      attr_reader :sprites

      def initialize(viewport, zoom: 0.5)
        sprite_class = defined?(SpriteSheet) ? SpriteSheet : NullSprite
        @sprites = MAX_ICONS.times.map do
          sprite = sprite_class.new(viewport, 2, 1)
          sprite.zoom_x = zoom
          sprite.zoom_y = zoom
          sprite.visible = false
          sprite
        end
        @signature = nil
        @ticks = 0
        @frame = 0
      end

      def data=(party)
        party = [] unless party.is_a?(Array)
        signature = party.map { |member| member.is_a?(Hash) ? member.sort_by { |key, _| key.to_s } : member }
        return if signature == @signature

        @signature = signature
        @sprites.each_with_index do |sprite, index|
          member = party[index]
          bitmap = member.is_a?(Hash) ? bitmap_for(member) : nil
          sprite.visible = !bitmap.nil?
          next unless bitmap

          sprite.bitmap = bitmap
          sprite.nb_x = 2
          sprite.sx = 0
        end
        @frame = 0
        @ticks = 0
      end

      def update
        return unless @sprites.any?(&:visible)

        @ticks += 1
        return if @ticks < FRAME_TICKS

        @ticks = 0
        @frame ^= 1
        @sprites.each { |sprite| sprite.sx = @frame if sprite.visible }
      end

      def dispose
        @sprites.each { |sprite| sprite.dispose if sprite.respond_to?(:dispose) }
      end

      private

      def bitmap_for(member)
        return nil unless defined?(RPG::Cache) && RPG::Cache.respond_to?(:b_icon)

        filename = if defined?(PFM::Pokemon) && PFM::Pokemon.respond_to?(:icon_filename)
                     PFM::Pokemon.icon_filename(
                       member['species_id'], member['form'], member['female'], member['shiny'], member['egg']
                     )
                   end
        RPG::Cache.b_icon(filename || '000')
      rescue StandardError
        begin
          RPG::Cache.b_icon('000')
        rescue StandardError
          nil
        end
      end
    end

    class LeaderboardMenuEntry
      class << self
        attr_reader :transport

        def configure(transport)
          @transport = transport
        end

        def register_with(menu)
          menu.register_button(:open_leaderboard) { !@transport.nil? }
          menu.prepend(MenuMethods) unless menu.ancestors.include?(MenuMethods)
        end
      end

      module MenuMethods
        def open_leaderboard
          call_scene(LeaderboardScene, LeaderboardMenuEntry.transport)
        end
      end
    end

    if defined?(GamePlay::Menu)
      LeaderboardMenuEntry.register_with(GamePlay::Menu)
    end

    self.configure_leaderboard_from_environment if
      defined?(DungeonCritters::Online::NetHttpTransport) &&
      DungeonCritters::Online.respond_to?(:configure_leaderboard_from_environment)

    if defined?(GamePlay::BaseCleanUpdate)
      class LeaderboardScene < GamePlay::BaseCleanUpdate
        VISIBLE_ROWS = 3
        attr_reader :screen

        def initialize(transport)
          super()
          @screen = LeaderboardScreen.new(
            transport,
            authorization_headers: lambda {
              if defined?(GameAuthRuntime) && GameAuthRuntime.configured? && GameAuthRuntime.authenticated?
                GameAuthRuntime.authorization_headers
              else
                {}
              end
            }
          )
        end

        def update_inputs
          return close if Input.trigger?(:B)
          return @screen.start_load if Input.trigger?(:A) && @screen.error?
          return scroll_rows(-1) if Input.trigger?(:UP) && @visible_offset.positive?
          return scroll_rows(1) if Input.trigger?(:DOWN) && @visible_offset < @screen.rows.length - VISIBLE_ROWS
          return navigate_page(-1) if Input.trigger?(:LEFT) && @screen.has_previous_page?
          return navigate_page(1) if Input.trigger?(:RIGHT) && @screen.has_next_page?

          true
        end

        def update_graphics
          @base_ui&.update_background_animation
          @screen.update
          @status_text.text = status_text if @status_text
          @row_texts&.each_with_index do |texts, index|
            row = @screen.rows[@visible_offset + index]
            @row_windows[index].visible = !row.nil?
            texts[0].text = row ? row_title(row) : ''
            texts[1].text = row ? Time.iso8601(row[:accepted_at]).strftime('%Y-%m-%d') : ''
            texts[2].text = row ? row_details(row) : ''
            if @party_strips
              @party_strips[index].data = row ? row[:party] : []
              @party_strips[index].update
            end
          end
          @page_text.text = page_text if @page_text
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
          # The book page already provides the frame; the windows only host text.
          @header_window = UI::Window.new(@viewport, 8, 2, 304, 40)
          @row_windows = VISIBLE_ROWS.times.map { |index| UI::Window.new(@viewport, 8, 44 + (index * 53), 304, 50) }
          @party_strips = @row_windows.each_with_index.map do |_window, row_index|
            strip = PartyIconStrip.new(@viewport, zoom: 0.75)
            strip.sprites.each_with_index do |sprite, icon_index|
              sprite.set_position(138 + (icon_index * 26), 44 + (row_index * 53) + 17)
              sprite.z = 30 if sprite.respond_to?(:z=)
            end
            strip
          end
          @footer_window = UI::Window.new(@viewport, 8, 205, 304, 34)
          if book
            [@header_window, *@row_windows, @footer_window].each do |window|
              window.back_opacity = 0 if window.respond_to?(:back_opacity=)
            end
            theme.prepare_window(@header_window, font: theme::FONT_SEMI)
            @status_text = theme.add_text(@header_window, 0, 0, 256, 22, '', font: theme::FONT_SEMI, style: :heading)
            @decor_stack = UI::SpriteStack.new(@viewport)
            theme.decorate(@decor_stack, 68, 42)
            @row_texts = @row_windows.map do |window|
              theme.prepare_window(window, font: theme::FONT_SMALL)
              [
                theme.add_text(window, 0, 0, 160, 16, ''),
                theme.add_text(window, 168, 0, 76, 16, '', align: 2),
                theme.add_text(window, 0, 17, 136, 12, '', font: theme::FONT_SMALL, style: :muted)
              ]
            end
            theme.prepare_window(@footer_window, font: theme::FONT_SMALL)
            @page_text = theme.add_text(@footer_window, 0, 0, 256, 14, '', font: theme::FONT_SMALL, style: :muted)
            add_disposable(*@decor_stack.stack)
          else
            @status_text = @header_window.add_text(0, 0, 272, 16, '')
            @row_texts = @row_windows.map do |window|
              [
                window.add_text(0, 0, 160, 16, ''),
                window.add_text(168, 0, 76, 16, '', 2),
                window.add_text(0, 17, 136, 12, '')
              ]
            end
            @page_text = @footer_window.add_text(0, 0, 272, 16, '')
          end
          @visible_offset = 0
          @screen.start_load
        end

        def status_text
          return Text.get(:rank_loading) if @screen.loading?
          return Text.get(:rank_error, error: @screen.error) if @screen.error?
          return Text.get(:rank_empty) if @screen.rows.empty?

          Text.get(:rank_title)
        end

        def row_title(row)
          own_marker = row[:is_self] ? ' *' : ''
          "#{row[:position]}.#{own_marker} #{row[:alias]}"
        end

        def row_details(row)
          Text.get(:rank_details, medals: row[:medals], species: row[:species_caught], time: row[:play_time])
        end

        def page_text
          controls = []
          controls << Text.get(:rank_pages) if @screen.has_previous_page? || @screen.has_next_page?
          controls << Text.get(:rank_rows) if @screen.rows.length > VISIBLE_ROWS
          controls << Text.get(:rank_retry) if @screen.error?
          controls << Text.get(:back)
          controls.join(' | ')
        end

        def scroll_rows(delta)
          maximum = [@screen.rows.length - @row_texts.length, 0].max
          @visible_offset = (@visible_offset + delta).clamp(0, maximum)
          false
        end

        def navigate_page(direction)
          @visible_offset = 0
          direction.negative? ? @screen.previous_page : @screen.next_page
        end

        def close
          @screen.cancel
          @party_strips&.each(&:dispose)
          @party_strips = nil
          @running = false
          false
        end
      end
    end
  end
end
