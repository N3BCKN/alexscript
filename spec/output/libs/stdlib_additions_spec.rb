require 'openssl'
require 'aruba/rspec'

RSpec.describe 'Standard library additions for Welfe', type: :aruba do
  let(:main_file_path) { File.expand_path('../../../lib/alexscript.rb', File.dirname(__FILE__)) }

  def wynik(code)
    run_command_and_stop "ruby #{main_file_path} '#{code}'"
    last_command_started.output.strip.gsub(/[\\"]/, '')
  end

  def blad(code)
    run_command "ruby #{main_file_path} '#{code}'"
    stop_all_commands
    last_command_started.output
  end

  describe 'Digest.scrypt' do
    it 'matches the RFC 7914 test vector' do
      code = '
        import("digest")
        pokazl Digest.scrypt("password", "NaCl", 1024, 8, 16, 64)
      '
      expect(wynik(code)).to eq('fdbabe1c9d3472007856e7190d01e9fe7c6ad7cbc8237830e77376634b373162' \
                                '2eaf30d92e22a3886ff109279d9830dac727afb94a83ee6d8360cbdfa2cc0640')
    end

    it 'defaults to a 32-byte result' do
      expect(wynik('import("digest")
        pokazl Digest.scrypt("abc", "sol", 16, 1, 1).dlg()')).to eq('64')
    end

    it 'rejects n that is not a power of two' do
      expect(blad('import("digest")
        Digest.scrypt("abc", "sol", 1000, 1, 1)')).to include('potęgą dwójki')
    end

    it 'rejects oversized parameters' do
      expect(blad('import("digest")
        Digest.scrypt("abc", "sol", 2097152, 1, 1)')).to include('najwyżej 2^20')
    end
  end

  describe 'liczba(baza)' do
    it 'parses hexadecimal into an integer' do
      expect(wynik('pokazl "ff".liczba(16)
        pokazl "FF".liczba(16).typ()')).to eq("255\ncalkowita")
    end

    it 'parses a 256-bit value exactly' do
      code = 'pokazl "ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff".liczba(16) == 2 ** 256 - 1'
      expect(wynik(code)).to eq('prawda')
    end

    it 'returns nic for invalid digits instead of a partial value' do
      expect(wynik('pokazl "12g4".liczba(16)
        pokazl "".liczba(16)
        pokazl "9".liczba(8)')).to eq("nic\nnic\nnic")
    end

    it 'keeps the float behaviour without a base' do
      expect(wynik('pokazl "42".liczba()')).to eq('42.0')
    end

    it 'rejects an invalid base' do
      expect(blad('pokazl "10".liczba(37)')).to include('Podstawa liczby musi być liczbą całkowitą z zakresu 2–36')
    end
  end

  describe 'szesnastkowo(szerokosc)' do
    it 'pads to a fixed width' do
      expect(wynik('pokazl (255).szesnastkowo(8)
        pokazl (0).szesnastkowo(2)')).to eq("000000ff\n00")
    end

    it 'refuses a number that does not fit' do
      expect(blad('pokazl (256).szesnastkowo(2)')).to include('nie mieści się w 2 znakach')
    end

    it 'refuses negative numbers' do
      expect(blad('pokazl (-1).szesnastkowo(2)')).to include('wymaga liczby nieujemnej')
    end

    it 'round-trips with liczba(16)' do
      expect(wynik('niech n = 123456789012345678901234567890
        pokazl n.szesnastkowo(64).liczba(16) == n')).to eq('prawda')
    end
  end

  describe 'strict Ed25519 in Podpis' do
    let(:tozsamosc) { '01' + '00' * 31 }

    it 'rejects the trivial forgery under the identity key that OpenSSL accepts' do
      code = "import(\"podpis\")
        pokazl Podpis.weryfikuj(\"#{tozsamosc}\", \"dowolna wiadomosc\", \"#{tozsamosc}#{'00' * 32}\")"
      expect(wynik(code)).to eq('falsz')
    end

    it 'rejects small-order public keys of order 2, 4 and 8' do
      %w[
        ecffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f
        0000000000000000000000000000000000000000000000000000000000000000
        26e8958fc2b227b045c3f489f2ef98f0d5dfac05d3c63339b13802886d53fc05
      ].each do |klucz|
        code = "import(\"podpis\")
          pokazl Podpis.weryfikuj(\"#{klucz}\", \"m\", \"#{tozsamosc}#{'00' * 32}\")"
        expect(wynik(code)).to eq('falsz')
      end
    end

    it 'refuses an address for a small-order key' do
      expect(blad("import(\"podpis\")
        Podpis.adres(\"#{tozsamosc}\")")).to include('Niepoprawny klucz publiczny')
    end

    it 'rejects a non-canonical S (S + L)' do
      code = '
        import("podpis")
        niech p = Podpis.z_ziarna("strict")
        niech s = Podpis.podpisz(p["prywatny"], "m")
        niech L = 2 ** 252 + 27742317777372353535851937790883648493
        niech r = s.wydziel(0, 64)
        niech s_le = s.wydziel(64, 64)
        niech bajty = []
        dla niech k = 0; 32; 1 { bajty.wstaw(0, s_le.wydziel(k * 2, 2)) }
        niech wartosc = bajty.zlacz("").liczba(16) + L
        niech be = wartosc.szesnastkowo(64)
        niech le = []
        dla niech k = 0; 32; 1 { le.wstaw(0, be.wydziel(k * 2, 2)) }
        pokazl Podpis.weryfikuj(p["publiczny"], "m", s)
        pokazl Podpis.weryfikuj(p["publiczny"], "m", r + le.zlacz(""))
      '
      expect(wynik(code)).to eq("prawda\nfalsz")
    end

    it 'still accepts ordinary signatures' do
      code = '
        import("podpis")
        niech p = Podpis.generuj()
        pokazl Podpis.weryfikuj(p["publiczny"], "abc", Podpis.podpisz(p["prywatny"], "abc"))
      '
      expect(wynik(code)).to eq('prawda')
    end
  end

  describe 'durable file writes' do
    it 'replaces a file atomically without leaving temporary files' do
      code = '
        import("plik")
        Plik.zapisz_atomowo("dane.txt", "pierwsza")
        Plik.zapisz_atomowo("dane.txt", "druga")
        pokazl Plik.czytaj("dane.txt")
        pokazl Plik.lista(".").filtruj(fn(n) { n.zawiera(".tmp") }).dlg()
      '
      expect(wynik(code)).to eq("druga\n0")
    end

    it 'appends with fsync and syncs an open file' do
      code = '
        import("plik")
        Plik.dopisz_trwale("log.txt", "a")
        Plik.dopisz_trwale("log.txt", "b")
        pokazl Plik.czytaj("log.txt")
        niech f = Plik.nowy("inny.txt", "w")
        f.zapisz("x")
        pokazl f.synchronizuj()
        f.zamknij()
      '
      expect(wynik(code)).to eq("ab\nprawda")
    end
  end

  describe 'ARGUMENTY' do
    it 'passes everything after the program file to the program' do
      write_file('arg.as', "pokazl ARGUMENTY\npokazl ARGUMENTY.dlg()")
      run_command_and_stop "ruby #{main_file_path} arg.as --siec regtest -p 5"
      expect(last_command_started.output.strip.gsub(/[\\"]/, '')).to eq("[--siec, regtest, -p, 5]\n4")
    end

    it 'is empty without program arguments and keeps interpreter options working' do
      write_file('arg.as', 'pokazl ARGUMENTY.dlg()')
      run_command_and_stop "ruby #{main_file_path} -t arg.as"
      expect(last_command_started.output).to include("0\nExecution time:")
    end
  end

  describe 'Szyfr' do
    it 'round-trips text and produces a different ciphertext each time' do
      code = '
        import("szyfr")
        niech k = Szyfr.klucz_z_hasla("haslo", Szyfr.losowa_sol(), 1024, 8, 1)
        niech a = Szyfr.szyfruj(k, "Zażółć gęślą jaźń")
        pokazl Szyfr.odszyfruj(k, a) == "Zażółć gęślą jaźń"
        pokazl a != Szyfr.szyfruj(k, "Zażółć gęślą jaźń")
      '
      expect(wynik(code)).to eq("prawda\nprawda")
    end

    it 'produces standard AES-256-GCM that OpenSSL decrypts (nonce | ciphertext | tag)' do
      run_command_and_stop "ruby #{main_file_path} 'import(\"szyfr\")
        pokazl Szyfr.szyfruj(\"#{'11' * 32}\", \"wiadomosc\")'"
      hex = last_command_started.output.strip.delete('"')
      bajty = [hex].pack('H*')
      c = OpenSSL::Cipher.new('aes-256-gcm').decrypt
      c.key = ['11' * 32].pack('H*')
      c.iv = bajty[0, 12]
      c.auth_tag = bajty[-16..]
      c.auth_data = ''
      expect(c.update(bajty[12...-16]) + c.final).to eq('wiadomosc')
    end

    it 'derives keys with scrypt matching OpenSSL' do
      run_command_and_stop "ruby #{main_file_path} 'import(\"szyfr\")
        pokazl Szyfr.klucz_z_hasla(\"haslo\", \"#{'00' * 16}\", 1024, 8, 1)'"
      oczekiwany = OpenSSL::KDF.scrypt('haslo', salt: "\0" * 16, N: 1024, r: 8, p: 1, length: 32).unpack1('H*')
      expect(last_command_started.output.strip.delete('"')).to eq(oczekiwany)
    end

    it 'rejects a wrong key and a tampered ciphertext the same way' do
      code = '
        import("szyfr")
        niech sol = Szyfr.losowa_sol()
        niech k = Szyfr.klucz_z_hasla("dobre", sol, 1024, 8, 1)
        niech c = Szyfr.szyfruj(k, "tajne")
        proba { Szyfr.odszyfruj(Szyfr.klucz_z_hasla("zle", sol, 1024, 8, 1), c) } zlap (e) { pokazl e["wiadomosc"].zawiera("zły klucz albo zmienione dane") }
        niech zmieniony = c.wydziel(0, 30) + (c.indeks(30) == "0" ? "1" : "0") + c.wycinek(31, c.dlg() - 1)
        proba { Szyfr.odszyfruj(k, zmieniony) } zlap (e) { pokazl e["wiadomosc"].zawiera("zły klucz albo zmienione dane") }
      '
      expect(wynik(code)).to eq("prawda\nprawda")
    end

    it 'validates its inputs' do
      expect(blad('import("szyfr")
        Szyfr.szyfruj("abcd", "x")')).to include('Klucz musi mieć 32 bajty')
      expect(blad('import("szyfr")
        Szyfr.klucz_z_hasla("h", "00")')).to include('co najmniej 16 bajtów')
    end
  end

  describe 'napis.szesnastkowo()' do
    it 'gives the UTF-8 bytes as hex' do
      expect(wynik('pokazl "Welfe".szesnastkowo()
        pokazl "ż".szesnastkowo()')).to eq("57656c6665\nc5bc")
    end
  end
end

