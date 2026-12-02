# frozen_string_literal: true

require 'json'

module AlexScript
  module Utils
    # Read-only runtime half of the Magazyn package manager: finds the
    # project's lockfile and maps `import("zubr")` to a file on disk. It never
    # touches the network — installing is the `magazyn` CLI's job.
    #
    # The lockfile format is a contract with Magazyn: this reader accepts
    # format 1 only and asks for a newer interpreter otherwise.
    module MagazynRuntime
      BLOKADA = 'magazyn.blokada.json'
      MANIFEST = 'magazyn.json'
      KATALOG_WENDORA = 'magazyn'
      OBSLUGIWANY_FORMAT = 1
      NAZWA_PACZKI = %r{\A([a-z][a-z0-9-]{1,39})(?:/(.+))?\z}

      Paczka = Struct.new(:nazwa, :katalog, :plik)

      module_function

      def nazwa_paczki?(nazwa)
        NAZWA_PACZKI.match?(nazwa)
      end

      def jawna_sciezka?(nazwa)
        nazwa.start_with?('./', '../', '/')
      end

      def dom
        File.expand_path(ENV['MAGAZYN_DOM'] || File.join(Dir.home, '.alexscript', 'magazyn'))
      end

      # Walk up from `start`, stopping after a directory that contains .git,
      # after the home directory, or at the filesystem root.
      def znajdz_blokade(start)
        katalog = File.expand_path(start)
        dom_uzytkownika = File.expand_path(Dir.home)
        loop do
          return katalog if File.file?(File.join(katalog, BLOKADA))
          return nil if File.exist?(File.join(katalog, '.git')) || katalog == dom_uzytkownika

          rodzic = File.dirname(katalog)
          return nil if rodzic == katalog

          katalog = rodzic
        end
      end

      def wczytaj_blokade(katalog)
        @blokady ||= {}
        @blokady[katalog] ||= begin
          dane = JSON.parse(File.read(File.join(katalog, BLOKADA)))
          unless dane['format'] == OBSLUGIWANY_FORMAT
            blad("#{BLOKADA} ma format #{dane['format'].inspect}, a ten interpreter obsługuje format " \
                 "#{OBSLUGIWANY_FORMAT} — zaktualizuj AlexScript")
          end
          dane['paczki'] || {}
        rescue JSON::ParserError
          blad("Uszkodzony plik #{File.join(katalog, BLOKADA)}")
        end
      end

      # Returns a Paczka, or nil when the project has no lockfile or the
      # lockfile does not list this name (caller then falls back to files).
      def rozwiaz(nazwa, katalog_startowy)
        m = NAZWA_PACZKI.match(nazwa)
        return nil unless m

        katalog_blokady = znajdz_blokade(katalog_startowy)
        return nil unless katalog_blokady

        wpis = wczytaj_blokade(katalog_blokady)[m[1]]
        return nil unless wpis

        katalog = katalog_paczki(m[1], wpis, katalog_blokady)
        Paczka.new(m[1], katalog, plik_w_paczce(m[1], katalog, m[2]))
      end

      def katalog_paczki(nazwa, wpis, katalog_blokady)
        katalog =
          if wpis['zrodlo'] == 'sciezka'
            File.expand_path(wpis['sciezka'], katalog_blokady)
          else
            wendor = File.join(katalog_blokady, KATALOG_WENDORA, nazwa)
            if File.directory?(wendor)
              wendor
            else
              File.join(dom, 'paczki', nazwa, "#{wpis['wersja']}-#{wpis['commit'].to_s[0, 12]}")
            end
          end
        unless File.file?(File.join(katalog, MANIFEST))
          blad("Paczka '#{nazwa}' #{wpis['wersja']} nie jest zainstalowana — uruchom 'magazyn instaluj'")
        end
        katalog
      end

      # "zubr" → the manifest's entry file; "zubr/middleware" → middleware.as
      # next to the entry file. A path may not leave the package directory.
      def plik_w_paczce(nazwa, katalog, podsciezka)
        wejscie = begin
          JSON.parse(File.read(File.join(katalog, MANIFEST)))['wejscie']
        rescue JSON::ParserError
          nil
        end
        blad("Paczka '#{nazwa}' ma niepoprawny #{MANIFEST} (brak pola 'wejscie')") unless wejscie.is_a?(String)

        plik =
          if podsciezka
            wzgledna = podsciezka.end_with?('.as') ? podsciezka : "#{podsciezka}.as"
            File.expand_path(wzgledna, File.join(katalog, File.dirname(wejscie)))
          else
            File.expand_path(wejscie, katalog)
          end
        unless plik.start_with?(File.expand_path(katalog) + File::SEPARATOR)
          blad("Import '#{nazwa}/#{podsciezka}' wychodzi poza katalog paczki")
        end
        blad("Paczka '#{nazwa}' nie zawiera pliku #{plik.delete_prefix("#{katalog}/")}") unless File.file?(plik)
        plik
      end

      def blad(komunikat)
        raise AlexScriptError.new('BladImportu', komunikat)
      end

      def ostrzez(komunikat)
        $stderr.puts "Ostrzeżenie: #{komunikat}"
      end

      KATEGORIE = {
        variables: 'zmienną', functions: 'funkcję', classes: 'klasę', modules: 'moduł'
      }.freeze

      # Names the imported environment would overwrite in the importer.
      # The same object arriving twice (a file imported by two others) is fine.
      def kolizje(env, importowane)
        KATEGORIE.flat_map do |kategoria, opis|
          nasze = env.public_send(kategoria) || {}
          ich = importowane.public_send(kategoria) || {}
          ich.filter_map do |nazwa, wartosc|
            [opis, nazwa] if nasze.key?(nazwa) && !nasze[nazwa].equal?(wartosc)
          end
        end
      end

      def sprawdz_kolizje(env, importowane, paczka, nazwa_importu, linia)
        lista = kolizje(env, importowane)
        return if lista.empty?

        opis = lista.map { |rodzaj, nazwa| "#{rodzaj} #{nazwa}" }.join(', ')
        if paczka
          raise AlexScriptError.new(
            'BladImportu',
            "Paczka '#{paczka}' definiuje #{opis}, co koliduje z nazwą już istniejącą w importującym pliku. " \
            "Paczka powinna eksportować tylko modul #{nazwa_modulu(paczka)}",
            linia
          )
        end
        ostrzez("import '#{nazwa_importu}' nadpisuje #{opis} (w linii #{linia}); od AlexScriptu 1.0 będzie to błąd")
      end

      def nazwa_modulu(nazwa)
        nazwa.split('-').map(&:capitalize).join
      end
    end
  end
end
  