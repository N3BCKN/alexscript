# frozen_string_literal: true

require 'set'

module AlexScript
  module Utils
    # One ImportManager per program run, shared by every file the run loads,
    # so a file imported from several places is evaluated once and import
    # cycles across files are detected.
    #
    # Resolution order of import(nazwa):
    #   1. native library (czas, podpis, ...)
    #   2. explicit path: ./x, ../x, /x — relative to the importing file
    #   3. Magazyn package listed in the project's magazyn.blokada.json
    #   4. legacy: a file next to the importing file (pre-Magazyn behaviour)
    class ImportManager
      def initialize
        @imported_files = Set.new
        @current_import_stack = []
        @environments = {} # Przechowuje środowiska dla każdego pliku
        @paczki_katalogow = {} # package directory → package name
        @paczki_srodowisk = {}.compare_by_identity # env → package name
        @katalog_startowy = nil
      end

      def import_file(file_path, current_file = nil, parent_env = nil)
        @katalog_startowy ||= katalog_pliku(current_file)

        # ── Native library fast path ──
        if NativeClassRegistry.native_library?(file_path)
          return @environments[file_path] if @imported_files.include?(file_path)

          env = Core::Environment.new(parent_env)
          NativeClassRegistry.load_library(file_path, env)
          @environments[file_path] = env
          @imported_files.add(file_path)
          return env
        end

        absolute_path, paczka = resolve(file_path, current_file)
        ContextTracker.current_file = absolute_path
        check_circular_import(absolute_path)
        return @environments[absolute_path] if @imported_files.include?(absolute_path)

        @current_import_stack.push(absolute_path)

        begin
          code = File.read(absolute_path)
          lexer = Core::Lexer.new(code)
          parser = Core::Parser.new(lexer.tokenize!)
          interpreter = Core::Interpreter.new(self)

          env = Core::Environment.new(parent_env)

          interpreter.set_current_file(absolute_path)
          interpreter.interpret_ast(parser.parse!, env)

          @environments[absolute_path] = env
          @imported_files.add(absolute_path)
          @paczki_srodowisk[env] = paczka.nazwa if paczka

          env
        ensure
          @current_import_stack.pop
        end
      end

      # Package name if this environment came from a package's entry/sub-file.
      def paczka_srodowiska(env)
        @paczki_srodowisk[env]
      end

      # Name of the package a source file belongs to, nil for project files.
      def paczka_dla(plik)
        return nil unless plik.is_a?(String)

        sciezka = File.expand_path(plik)
        @paczki_katalogow.each do |katalog, nazwa|
          return nazwa if sciezka.start_with?(katalog + File::SEPARATOR)
        end
        nil
      end

      # canonical form shown to users in traces/errors; mirrors what resolve_path
      # would actually load without exposing the absolute filesystem path
      def canonical_display_name(file_path)
        return file_path if NativeClassRegistry.native_library?(file_path)

        file_path.end_with?('.as') ? file_path : "#{file_path}.as"
      end

      private

      def katalog_pliku(plik)
        plik.is_a?(String) && plik != 'main' ? File.dirname(File.expand_path(plik)) : Dir.pwd
      end

      def resolve(file_path, current_file)
        return [resolve_path(file_path, current_file), nil] if MagazynRuntime.jawna_sciezka?(file_path)

        if MagazynRuntime.nazwa_paczki?(file_path)
          paczka = MagazynRuntime.rozwiaz(file_path, @katalog_startowy)
          if paczka
            @paczki_katalogow[File.expand_path(paczka.katalog)] = paczka.nazwa
            return [paczka.plik, paczka]
          end
        end

        legacy = resolve_path(file_path, current_file)
        return [legacy, nil] if File.file?(legacy)

        if MagazynRuntime.nazwa_paczki?(file_path)
          nazwa = file_path.split('/').first
          raise AlexScriptError.new('BladImportu',
                                    "Nie znaleziono pliku ani paczki '#{file_path}' — " \
                                    "jeśli to paczka, uruchom 'magazyn dodaj #{nazwa}'")
        end
        [legacy, nil]
      end

      def resolve_path(file_path, current_file)
        normalized = file_path.end_with?('.as') ? file_path : "#{file_path}.as"
        if current_file && current_file != 'main'
          current_dir = File.dirname(File.expand_path(current_file))
          File.expand_path(normalized, current_dir)
        else
          File.expand_path(normalized)
        end
      end

      def check_circular_import(absolute_path)
        return unless @current_import_stack.include?(absolute_path)

        cykl = (@current_import_stack.drop_while { |p| p != absolute_path } + [absolute_path])
               .map { |p| File.basename(p) }
        raise AlexScriptError.new('BladImportu', "Cykliczny import: #{cykl.join(' -> ')}")
      end
    end
  end
end
