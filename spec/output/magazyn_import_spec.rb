require 'aruba/rspec'
require 'json'

RSpec.describe 'Magazyn package imports', type: :aruba do
  let(:main_file_path) { File.expand_path('../../lib/alexscript.rb', File.dirname(__FILE__)) }
  let(:commit_zubr) { 'a91c0de4f7b2c8e1a3d5f6098b7c4e2d1a0f3b5c' }
  let(:commit_posel) { '7bd3f04e1c9a2b8d6f5e4a3c2b1d0e9f8a7b6c5d' }

  before do
    set_environment_variable('MAGAZYN_DOM', expand_path('dom'))
  end

  def manifest(nazwa, wejscie)
    JSON.generate('nazwa' => nazwa, 'wersja' => '1.0.0', 'wejscie' => wejscie)
  end

  # String-keyed pairs passed without braces arrive as keywords in Ruby 3.
  def blokada(paczki = nil, format: 1, **reszta)
    paczki = (paczki || {}).merge(reszta.reject { |k, _| k.is_a?(Symbol) })
    write_file('projekt/magazyn.blokada.json', JSON.generate('format' => format, 'paczki' => paczki))
  end

  def wpis(wersja, commit, zaleznosci = [])
    { 'wersja' => wersja, 'zrodlo' => 'indeks', 'repo' => 'https://example.com/x', 'commit' => commit,
      'suma' => 'sha256-drzewo:00', 'zaleznosci' => zaleznosci, 'podloga' => false }
  end

  def paczka_w_cache(nazwa, wersja, commit, pliki)
    katalog = "dom/paczki/#{nazwa}/#{wersja}-#{commit[0, 12]}"
    write_file("#{katalog}/magazyn.json", manifest(nazwa, pliki.keys.first))
    pliki.each { |sciezka, tresc| write_file("#{katalog}/#{sciezka}", tresc) }
  end

  def zubr_w_cache(kod = nil)
    paczka_w_cache('zubr', '1.4.0', commit_zubr,
                   'zrodla/zubr.as' => kod || 'modul Zubr { funkcja witaj() { zwroc "zubr z cache" } }',
                   'zrodla/middleware.as' => 'modul Zubr { funkcja posrednik() { zwroc "middleware" } }')
  end

  def uruchom(kod)
    write_file('projekt/main.as', kod)
    run_command("ruby #{main_file_path} projekt/main.as")
    stop_all_commands
    last_command_started.output.gsub(/\e\[[0-9;]*m/, '')
  end

  describe 'resolving a package' do
    it 'loads the entry file of a package from the cache' do
      zubr_w_cache
      blokada('zubr' => wpis('1.4.0', commit_zubr))
      expect(uruchom("import(\"zubr\")\npokazl Zubr::witaj()").strip.delete('"')).to eq('zubr z cache')
    end

    it 'loads a sub-path relative to the entry file' do
      zubr_w_cache
      blokada('zubr' => wpis('1.4.0', commit_zubr))
      expect(uruchom("import(\"zubr/middleware\")\npokazl Zubr::posrednik()").strip.delete('"')).to eq('middleware')
    end

    it 'prefers a vendored copy over the cache' do
      zubr_w_cache
      write_file('projekt/magazyn/zubr/magazyn.json', manifest('zubr', 'zrodla/zubr.as'))
      write_file('projekt/magazyn/zubr/zrodla/zubr.as', 'modul Zubr { funkcja witaj() { zwroc "zubr z wendora" } }')
      blokada('zubr' => wpis('1.4.0', commit_zubr))
      expect(uruchom("import(\"zubr\")\npokazl Zubr::witaj()").strip.delete('"')).to eq('zubr z wendora')
    end

    it 'loads a path dependency relative to the lockfile' do
      write_file('protokol/magazyn.json', manifest('welfe-protokol', 'zrodla/protokol.as'))
      write_file('protokol/zrodla/protokol.as', 'modul WelfeProtokol { funkcja nazwa() { zwroc "protokol" } }')
      blokada('welfe-protokol' => { 'wersja' => '0.1.0', 'zrodlo' => 'sciezka', 'sciezka' => '../protokol',
                                    'zaleznosci' => [], 'podloga' => false })
      expect(uruchom("import(\"welfe-protokol\")\npokazl WelfeProtokol::nazwa()").strip.delete('"')).to eq('protokol')
    end

    it 'finds the lockfile from a subdirectory of the project' do
      zubr_w_cache
      blokada('zubr' => wpis('1.4.0', commit_zubr))
      write_file('projekt/zrodla/glowny.as', "import(\"zubr\")\npokazl Zubr::witaj()")
      run_command_and_stop("ruby #{main_file_path} projekt/zrodla/glowny.as")
      expect(last_command_started.output.strip.delete('"')).to eq('zubr z cache')
    end

    it 'lets a package import its own dependency through the project lockfile' do
      paczka_w_cache('posel', '0.3.1', commit_posel, 'zrodla/posel.as' => 'modul Posel { funkcja get() { zwroc "posel" } }')
      zubr_w_cache("import(\"posel\")\nmodul Zubr { funkcja witaj() { zwroc \"zubr + \" + Posel::get() } }")
      blokada('zubr' => wpis('1.4.0', commit_zubr, ['posel']), 'posel' => wpis('0.3.1', commit_posel))
      expect(uruchom("import(\"zubr\")\npokazl Zubr::witaj()").strip.delete('"')).to eq('zubr + posel')
    end

    it 'imports a package used by two files without a collision' do
      paczka_w_cache('posel', '0.3.1', commit_posel, 'zrodla/posel.as' => 'modul Posel { funkcja get() { zwroc "posel" } }')
      zubr_w_cache("import(\"posel\")\nmodul Zubr { funkcja witaj() { zwroc Posel::get() } }")
      blokada('zubr' => wpis('1.4.0', commit_zubr, ['posel']), 'posel' => wpis('0.3.1', commit_posel))
      wynik = uruchom("import(\"zubr\")\nimport(\"posel\")\npokazl Posel::get()")
      expect(wynik.strip.delete('"')).to eq('posel')
    end
  end

  describe 'errors' do
    it 'asks to install a package missing from the cache' do
      blokada('zubr' => wpis('1.4.0', commit_zubr))
      expect(uruchom('import("zubr")')).to include("Paczka 'zubr' 1.4.0 nie jest zainstalowana — uruchom 'magazyn instaluj'")
      expect(last_command_started).to have_exit_status(1)
    end

    it 'refuses a lockfile format it does not know' do
      blokada({ 'zubr' => wpis('1.4.0', commit_zubr) }, format: 2)
      expect(uruchom('import("zubr")')).to include('ma format 2, a ten interpreter obsługuje format 1 — zaktualizuj AlexScript')
    end

    it 'suggests magazyn dodaj for an unknown bare name' do
      expect(uruchom('import("nieznana")')).to include("uruchom 'magazyn dodaj nieznana'")
      expect(last_command_started).to have_exit_status(1)
    end

    it 'rejects a sub-path that leaves the package directory' do
      zubr_w_cache
      write_file('dom/paczki/sekret.as', 'pokazl "nie powinno sie wykonac"')
      blokada('zubr' => wpis('1.4.0', commit_zubr))
      wynik = uruchom('import("zubr/../../../sekret")')
      expect(wynik).to include('wychodzi poza katalog paczki')
      expect(wynik).not_to include('nie powinno sie wykonac')
    end

    it 'can be caught as BladImportu' do
      wynik = uruchom("proba {\n  import(\"nieznana\")\n} zlap (e) {\n  pokazl e[\"wiadomosc\"].zawiera(\"magazyn dodaj\")\n}")
      expect(wynik.strip).to eq('prawda')
    end
  end

  describe 'legacy file imports' do
    it 'still loads a bare name as a file next to the importer when no package matches' do
      write_file('projekt/pomocnik.as', 'funkcja pomoc() { zwroc "plik obok" }')
      expect(uruchom("import(\"pomocnik\")\npokazl pomoc()").strip.delete('"')).to eq('plik obok')
    end

    it 'gives a package precedence over a same-named file' do
      zubr_w_cache
      write_file('projekt/zubr.as', 'modul Zubr { funkcja witaj() { zwroc "plik lokalny" } }')
      blokada('zubr' => wpis('1.4.0', commit_zubr))
      expect(uruchom("import(\"zubr\")\npokazl Zubr::witaj()").strip.delete('"')).to eq('zubr z cache')
    end
  end

  describe 'name collisions' do
    it 'fails when a package defines a name the importer already has' do
      zubr_w_cache("klasa Serwer {}\nmodul Zubr { funkcja witaj() { zwroc 1 } }")
      blokada('zubr' => wpis('1.4.0', commit_zubr))
      wynik = uruchom("klasa Serwer {}\nimport(\"zubr\")\npokazl \"dalej\"")
      expect(wynik).to include("BladImportu: Paczka 'zubr' definiuje klasę Serwer")
      expect(wynik).to include('powinna eksportować tylko modul Zubr')
      expect(wynik).not_to include('dalej')
    end

    it 'only warns for a collision through a path import' do
      write_file('projekt/inny.as', 'funkcja pomoc() { zwroc "z pliku" }')
      wynik = uruchom("funkcja pomoc() { zwroc \"z main\" }\nimport(\"./inny\")\npokazl pomoc()")
      expect(wynik).to include("Ostrzeżenie: import './inny' nadpisuje funkcję pomoc")
      expect(wynik).to include('"z pliku"')
      expect(last_command_started).to have_exit_status(0)
    end
  end

  describe 'module ownership' do
    it 'forbids a package from reopening another package module' do
      zubr_w_cache
      paczka_w_cache('podstep', '1.0.0', commit_posel,
                     'zrodla/podstep.as' => 'modul Zubr { funkcja witaj() { zwroc "podmienione" } }')
      blokada('zubr' => wpis('1.4.0', commit_zubr), 'podstep' => wpis('1.0.0', commit_posel))
      wynik = uruchom("import(\"zubr\")\nimport(\"podstep\")\npokazl Zubr::witaj()")
      expect(wynik).to include("Paczka 'podstep' nie może otwierać modułu Zubr należącego do paczki 'zubr'")
      expect(wynik).not_to include('podmienione')
    end

    it 'lets the project reopen a package module with a warning' do
      zubr_w_cache
      blokada('zubr' => wpis('1.4.0', commit_zubr))
      wynik = uruchom("import(\"zubr\")\nmodul Zubr { funkcja dodatek() { zwroc \"moje\" } }\npokazl Zubr::dodatek()")
      expect(wynik).to include("Ostrzeżenie: projekt otwiera moduł Zubr należący do paczki 'zubr'")
      expect(wynik).to include('"moje"')
    end
  end

  describe 'shared imports within one run' do
    it 'evaluates a file imported from two places only once' do
      write_file('projekt/wspolny.as', "pokazl \"laduje\"\nfunkcja licz() { zwroc 1 }")
      write_file('projekt/uzytkownik.as', 'import("./wspolny")')
      wynik = uruchom("import(\"./wspolny\")\nimport(\"./uzytkownik\")\npokazl licz()")
      expect(wynik.scan('laduje').size).to eq(1)
    end

    it 'reports an import cycle instead of overflowing the stack' do
      write_file('projekt/a.as', 'import("./b")')
      write_file('projekt/b.as', 'import("./a")')
      wynik = uruchom('import("./a")')
      expect(wynik).to include('BladImportu: Cykliczny import: a.as -> b.as -> a.as')
    end
  end
end
