require 'aruba/rspec'

RSpec.describe 'Podpis native library', type: :aruba do
  let(:main_file_path) { File.expand_path('../../../lib/alexscript.rb', File.dirname(__FILE__)) }

  # RFC 8032, section 7.1 — TEST 1 (empty message) and TEST 2 (message 0x72 = "r")
  let(:rfc1_priv) { '9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60' }
  let(:rfc1_pub)  { 'd75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a' }
  let(:rfc1_sig)  { 'e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b' }
  let(:rfc2_priv) { '4ccd089b28ff96da9db6c346ec114e0f5b8a319f35aba624da8cf6ed4fb8a6fb' }
  let(:rfc2_pub)  { '3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c' }
  let(:rfc2_sig)  { '92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da085ac1e43e15996e458f3613d0f11d8c387b2eaeb4302aeeb00d291612bb0c00' }

  # secp256k1 vector produced by an independent implementation (Python `cryptography`)
  # for the message "przelew 100 groszy"; ext_sig_high is the malleable high-S twin.
  let(:ext_pub)       { '02085fe2ca7a5758957ea811bd8e743d9cee6bc20072f1470a888c43a1091a8e8b' }
  let(:ext_sig_low)   { 'f149cda729035efdde2b3bee7d5fb9b0e36224cbcda137db1ad7c81750ae84d769c554a361ed7abf76ae0263aa72e556f34f220687cfad74ac89fc32d20376fd' }
  let(:ext_sig_high)  { 'f149cda729035efdde2b3bee7d5fb9b0e36224cbcda137db1ad7c81750ae84d7963aab5c9e1285408951fd9c558d1aa7c75fbae02778f2c713486259fe32ca44' }

  # secp256k1 generator point G (public key for private scalar 1) and group order n
  let(:secp_g)     { '0279be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798' }
  let(:secp_order) { 'fffffffffffffffffffffffffffffffebaaedce6af48a03bbfd25e8cd0364141' }

  describe 'Class basics' do
    it 'cannot be instantiated' do
      code = '
        import("podpis")
        niech p = Podpis.nowy()
      '
      run_command "ruby #{main_file_path} '#{code}'"
      expect(last_command_started).to have_output(/Podpis jest klasą statyczną/)
      expect(last_command_started).to have_exit_status(1)
    end

    it 'is unavailable without import' do
      code = '
        niech p = Podpis.generuj()
      '
      run_command "ruby #{main_file_path} '#{code}'"
      expect(last_command_started).to have_exit_status(1)
    end

    it 'exposes DOMYSLNY_ALGORYTM constant' do
      code = '
        import("podpis")
        pokazl Podpis.DOMYSLNY_ALGORYTM
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip.gsub(/[\\"]/, '')).to eq('ed25519')
    end

    it 'exposes DOMYSLNY_PREFIKS constant' do
      code = '
        import("podpis")
        pokazl Podpis.DOMYSLNY_PREFIKS
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip.gsub(/[\\"]/, '')).to eq('AS')
    end

    it 'lists available algorithms' do
      code = '
        import("podpis")
        pokazl Podpis.algorytmy()
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip.gsub(/[\\"]/, '')).to eq('[ed25519, secp256k1]')
    end

    it 'rejects arguments to algorytmy' do
      code = '
        import("podpis")
        Podpis.algorytmy(1)
      '
      run_command "ruby #{main_file_path} '#{code}'"
      expect(last_command_started).to have_output(/Podpis.algorytmy oczekuje 0 argumentów, otrzymano 1/)
      expect(last_command_started).to have_exit_status(1)
    end

    it 'errors are catchable with proba/zlap' do
      code = '
        import("podpis")
        proba {
          Podpis.generuj("rsa")
        } zlap (e) {
          pokazl e["wiadomosc"].zawiera("Nieznany algorytm")
        }
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip).to eq('prawda')
    end
  end

  describe 'Podpis.generuj' do
    it 'defaults to ed25519' do
      code = '
        import("podpis")
        pokazl Podpis.generuj()["algorytm"]
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip.gsub(/[\\"]/, '')).to eq('ed25519')
    end

    it 'returns object with algorytm, prywatny and publiczny keys' do
      code = '
        import("podpis")
        pokazl Podpis.generuj().klucze()
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip.gsub(/[\\"]/, '')).to eq('[algorytm, prywatny, publiczny]')
    end

    it 'produces 64-char hex keys for ed25519' do
      code = '
        import("podpis")
        niech p = Podpis.generuj("ed25519")
        pokazl p["prywatny"].dlg()
        pokazl p["publiczny"].dlg()
        pokazl Wyrazenie.nowy("^[0-9a-f]+$").pasuje(p["prywatny"])
        pokazl Wyrazenie.nowy("^[0-9a-f]+$").pasuje(p["publiczny"])
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip.split("\n").map(&:strip)).to eq(%w[64 64 prawda prawda])
    end

    it 'produces 64-char private and 66-char compressed public key for secp256k1' do
      code = '
        import("podpis")
        niech p = Podpis.generuj("secp256k1")
        pokazl p["algorytm"]
        pokazl p["prywatny"].dlg()
        pokazl p["publiczny"].dlg()
        pokazl Wyrazenie.nowy("^0[23][0-9a-f]+$").pasuje(p["publiczny"])
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip.gsub(/[\\"]/, '').split("\n").map(&:strip))
        .to eq(%w[secp256k1 64 66 prawda])
    end

    it 'generates a different key pair on every call' do
      code = '
        import("podpis")
        niech a = Podpis.generuj()
        niech b = Podpis.generuj()
        pokazl a["prywatny"] != b["prywatny"]
        pokazl a["publiczny"] != b["publiczny"]
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip.split("\n").map(&:strip)).to eq(%w[prawda prawda])
    end

    it 'accepts algorithm name case-insensitively' do
      code = '
        import("podpis")
        pokazl Podpis.generuj("SECP256K1")["algorytm"]
        pokazl Podpis.generuj("Ed25519")["algorytm"]
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip.gsub(/[\\"]/, '').split("\n").map(&:strip))
        .to eq(%w[secp256k1 ed25519])
    end

    it 'rejects unknown algorithm' do
      code = '
        import("podpis")
        Podpis.generuj("rsa")
      '
      run_command "ruby #{main_file_path} '#{code}'"
      expect(last_command_started).to have_output(/Nieznany algorytm .rsa. — dostępne: ed25519, secp256k1/)
      expect(last_command_started).to have_exit_status(1)
    end

    it 'rejects non-string algorithm name' do
      code = '
        import("podpis")
        Podpis.generuj(25519)
      '
      run_command "ruby #{main_file_path} '#{code}'"
      expect(last_command_started).to have_output(/Nazwa algorytmu musi być tekstem/)
      expect(last_command_started).to have_exit_status(1)
    end

    it 'rejects too many arguments' do
      code = '
        import("podpis")
        Podpis.generuj("ed25519", "x")
      '
      run_command "ruby #{main_file_path} '#{code}'"
      expect(last_command_started).to have_output(/Podpis.generuj oczekuje 0–1 argumentów, otrzymano 2/)
      expect(last_command_started).to have_exit_status(1)
    end
  end

  describe 'Podpis.z_ziarna' do
    it 'is deterministic for the same seed' do
      code = '
        import("podpis")
        niech a = Podpis.z_ziarna("moje bardzo tajne ziarno")
        niech b = Podpis.z_ziarna("moje bardzo tajne ziarno")
        pokazl a["prywatny"] == b["prywatny"]
        pokazl a["publiczny"] == b["publiczny"]
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip.split("\n").map(&:strip)).to eq(%w[prawda prawda])
    end

    it 'gives different keys for different seeds' do
      code = '
        import("podpis")
        pokazl Podpis.z_ziarna("alfa")["publiczny"] != Podpis.z_ziarna("beta")["publiczny"]
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip).to eq('prawda')
    end

    it 'gives different private keys per algorithm for the same seed' do
      code = '
        import("podpis")
        niech e = Podpis.z_ziarna("wspolne")
        niech k = Podpis.z_ziarna("wspolne", "secp256k1")
        pokazl e["prywatny"] != k["prywatny"]
        pokazl k["algorytm"]
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip.gsub(/[\\"]/, '').split("\n").map(&:strip))
        .to eq(%w[prawda secp256k1])
    end

    it 'handles Polish characters in seed' do
      code = '
        import("podpis")
        niech a = Podpis.z_ziarna("zażółć gęślą jaźń")
        niech b = Podpis.z_ziarna("zazolc gesla jazn")
        pokazl a["publiczny"].dlg()
        pokazl a["publiczny"] != b["publiczny"]
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip.split("\n").map(&:strip)).to eq(%w[64 prawda])
    end

    it 'produces keys consistent with klucz_publiczny' do
      code = '
        import("podpis")
        niech k = Podpis.z_ziarna("spojnosc", "secp256k1")
        pokazl Podpis.klucz_publiczny(k["prywatny"], "secp256k1") == k["publiczny"]
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip).to eq('prawda')
    end

    it 'rejects empty seed' do
      code = '
        import("podpis")
        Podpis.z_ziarna("")
      '
      run_command "ruby #{main_file_path} '#{code}'"
      expect(last_command_started).to have_output(/Ziarno musi być niepustym tekstem/)
      expect(last_command_started).to have_exit_status(1)
    end

    it 'rejects non-string seed' do
      code = '
        import("podpis")
        Podpis.z_ziarna(12345)
      '
      run_command "ruby #{main_file_path} '#{code}'"
      expect(last_command_started).to have_output(/Ziarno musi być niepustym tekstem/)
      expect(last_command_started).to have_exit_status(1)
    end

    it 'requires a seed argument' do
      code = '
        import("podpis")
        Podpis.z_ziarna()
      '
      run_command "ruby #{main_file_path} '#{code}'"
      expect(last_command_started).to have_output(/Podpis.z_ziarna oczekuje 1–2 argumentów, otrzymano 0/)
      expect(last_command_started).to have_exit_status(1)
    end
  end

  describe 'Podpis.klucz_publiczny' do
    it 'derives the public key matching generuj' do
      code = '
        import("podpis")
        niech p = Podpis.generuj()
        pokazl Podpis.klucz_publiczny(p["prywatny"]) == p["publiczny"]
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip).to eq('prawda')
    end

    it 'matches RFC 8032 test vector 1' do
      code = "
        import(\"podpis\")
        pokazl Podpis.klucz_publiczny(\"#{rfc1_priv}\")
      "
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip.gsub(/[\\"]/, '')).to eq(rfc1_pub)
    end

    it 'matches RFC 8032 test vector 2' do
      code = "
        import(\"podpis\")
        pokazl Podpis.klucz_publiczny(\"#{rfc2_priv}\", \"ed25519\")
      "
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip.gsub(/[\\"]/, '')).to eq(rfc2_pub)
    end

    it 'returns the secp256k1 generator point for private scalar 1' do
      code = '
        import("podpis")
        pokazl Podpis.klucz_publiczny("0000000000000000000000000000000000000000000000000000000000000001", "secp256k1")
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip.gsub(/[\\"]/, '')).to eq(secp_g)
    end

    it 'accepts uppercase hex' do
      code = "
        import(\"podpis\")
        pokazl Podpis.klucz_publiczny(\"#{rfc1_priv.upcase}\")
      "
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip.gsub(/[\\"]/, '')).to eq(rfc1_pub)
    end

    it 'rejects private key of wrong length' do
      code = '
        import("podpis")
        Podpis.klucz_publiczny("abcd")
      '
      run_command "ruby #{main_file_path} '#{code}'"
      expect(last_command_started).to have_output(/Niepoprawny klucz prywatny — oczekiwano 64 znaków hex/)
      expect(last_command_started).to have_exit_status(1)
    end

    it 'rejects non-hex private key' do
      code = '
        import("podpis")
        Podpis.klucz_publiczny("zz61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60")
      '
      run_command "ruby #{main_file_path} '#{code}'"
      expect(last_command_started).to have_output(/Niepoprawny klucz prywatny/)
      expect(last_command_started).to have_exit_status(1)
    end

    it 'rejects zero scalar for secp256k1' do
      code = '
        import("podpis")
        Podpis.klucz_publiczny("0000000000000000000000000000000000000000000000000000000000000000", "secp256k1")
      '
      run_command "ruby #{main_file_path} '#{code}'"
      expect(last_command_started).to have_output(/wartość spoza zakresu krzywej/)
      expect(last_command_started).to have_exit_status(1)
    end

    it 'rejects scalar equal to the group order for secp256k1' do
      code = "
        import(\"podpis\")
        Podpis.klucz_publiczny(\"#{secp_order}\", \"secp256k1\")
      "
      run_command "ruby #{main_file_path} '#{code}'"
      expect(last_command_started).to have_output(/wartość spoza zakresu krzywej/)
      expect(last_command_started).to have_exit_status(1)
    end

    it 'rejects non-string private key' do
      code = '
        import("podpis")
        Podpis.klucz_publiczny(nic)
      '
      run_command "ruby #{main_file_path} '#{code}'"
      expect(last_command_started).to have_output(/Niepoprawny klucz prywatny/)
      expect(last_command_started).to have_exit_status(1)
    end
  end

  describe 'Ed25519 signing and verification' do
    it 'reproduces RFC 8032 test vector 1 signature exactly' do
      code = "
        import(\"podpis\")
        pokazl Podpis.podpisz(\"#{rfc1_priv}\", \"\")
      "
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip.gsub(/[\\"]/, '')).to eq(rfc1_sig)
    end

    it 'reproduces RFC 8032 test vector 2 signature exactly' do
      code = "
        import(\"podpis\")
        pokazl Podpis.podpisz(\"#{rfc2_priv}\", \"r\")
      "
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip.gsub(/[\\"]/, '')).to eq(rfc2_sig)
    end

    it 'verifies RFC 8032 test vector 2' do
      code = "
        import(\"podpis\")
        pokazl Podpis.weryfikuj(\"#{rfc2_pub}\", \"r\", \"#{rfc2_sig}\")
      "
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip).to eq('prawda')
    end

    it 'returns a 128-char hex signature' do
      code = '
        import("podpis")
        niech p = Podpis.generuj()
        niech s = Podpis.podpisz(p["prywatny"], "wiadomosc")
        pokazl s.dlg()
        pokazl Wyrazenie.nowy("^[0-9a-f]+$").pasuje(s)
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip.split("\n").map(&:strip)).to eq(%w[128 prawda])
    end

    it 'is deterministic' do
      code = '
        import("podpis")
        niech p = Podpis.generuj()
        pokazl Podpis.podpisz(p["prywatny"], "abc") == Podpis.podpisz(p["prywatny"], "abc")
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip).to eq('prawda')
    end

    it 'round-trips sign and verify' do
      code = '
        import("podpis")
        niech p = Podpis.generuj()
        niech s = Podpis.podpisz(p["prywatny"], "przelew 100 groszy")
        pokazl Podpis.weryfikuj(p["publiczny"], "przelew 100 groszy", s)
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip).to eq('prawda')
    end

    it 'rejects a modified message' do
      code = '
        import("podpis")
        niech p = Podpis.generuj()
        niech s = Podpis.podpisz(p["prywatny"], "przelew 100 groszy")
        pokazl Podpis.weryfikuj(p["publiczny"], "przelew 900 groszy", s)
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip).to eq('falsz')
    end

    it 'rejects a signature made with a different key' do
      code = '
        import("podpis")
        niech a = Podpis.generuj()
        niech b = Podpis.generuj()
        niech s = Podpis.podpisz(a["prywatny"], "abc")
        pokazl Podpis.weryfikuj(b["publiczny"], "abc", s)
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip).to eq('falsz')
    end

    it 'rejects a tampered signature' do
      code = '
        import("podpis")
        funkcja podmien_pierwszy(tekst) {
          niech znak = "a"
          jesli tekst.indeks(0) == "a" { znak = "b" }
          zwroc znak + tekst.wycinek(1, tekst.dlg() - 1)
        }
        niech p = Podpis.generuj()
        niech s = Podpis.podpisz(p["prywatny"], "abc")
        pokazl Podpis.weryfikuj(p["publiczny"], "abc", podmien_pierwszy(s))
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip).to eq('falsz')
    end

    it 'signs Polish UTF-8 text' do
      code = '
        import("podpis")
        niech p = Podpis.generuj()
        niech s = Podpis.podpisz(p["prywatny"], "Zażółć gęślą jaźń")
        pokazl Podpis.weryfikuj(p["publiczny"], "Zażółć gęślą jaźń", s)
        pokazl Podpis.weryfikuj(p["publiczny"], "Zazolc gesla jazn", s)
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip.split("\n").map(&:strip)).to eq(%w[prawda falsz])
    end

    it 'signs a long message' do
      code = '
        import("podpis")
        niech tekst = ""
        dla niech k = 0; 5000; 1 {
          tekst += "blok #{k};"
        }
        niech p = Podpis.generuj()
        niech s = Podpis.podpisz(p["prywatny"], tekst)
        pokazl Podpis.weryfikuj(p["publiczny"], tekst, s)
        pokazl Podpis.weryfikuj(p["publiczny"], tekst + " ", s)
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip.split("\n").map(&:strip)).to eq(%w[prawda falsz])
    end

    it 'distinguishes messages differing only by whitespace' do
      code = '
        import("podpis")
        niech p = Podpis.generuj()
        niech s = Podpis.podpisz(p["prywatny"], "a b")
        pokazl Podpis.weryfikuj(p["publiczny"], "a  b", s)
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip).to eq('falsz')
    end
  end

  describe 'secp256k1 signing and verification' do
    it 'round-trips sign and verify' do
      code = '
        import("podpis")
        niech k = Podpis.generuj("secp256k1")
        niech s = Podpis.podpisz(k["prywatny"], "przelew 100 groszy", "secp256k1")
        pokazl s.dlg()
        pokazl Podpis.weryfikuj(k["publiczny"], "przelew 100 groszy", s)
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip.split("\n").map(&:strip)).to eq(%w[128 prawda])
    end

    it 'rejects a modified message' do
      code = '
        import("podpis")
        niech k = Podpis.generuj("secp256k1")
        niech s = Podpis.podpisz(k["prywatny"], "abc", "secp256k1")
        pokazl Podpis.weryfikuj(k["publiczny"], "abd", s)
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip).to eq('falsz')
    end

    it 'rejects a signature made with a different key' do
      code = '
        import("podpis")
        niech a = Podpis.generuj("secp256k1")
        niech b = Podpis.generuj("secp256k1")
        niech s = Podpis.podpisz(a["prywatny"], "abc", "secp256k1")
        pokazl Podpis.weryfikuj(b["publiczny"], "abc", s)
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip).to eq('falsz')
    end

    it 'produces only valid low-S signatures across many runs' do
      code = '
        import("podpis")
        niech k = Podpis.generuj("secp256k1")
        niech poprawne = 0
        dla niech n = 0; 40; 1 {
          niech msg = "wiadomosc #{n}"
          niech s = Podpis.podpisz(k["prywatny"], msg, "secp256k1")
          jesli Podpis.weryfikuj(k["publiczny"], msg, s) { poprawne += 1 }
        }
        pokazl poprawne
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip).to eq('40')
    end

    it 'verifies a signature produced by an independent implementation' do
      code = "
        import(\"podpis\")
        pokazl Podpis.weryfikuj(\"#{ext_pub}\", \"przelew 100 groszy\", \"#{ext_sig_low}\")
      "
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip).to eq('prawda')
    end

    it 'rejects the malleable high-S twin of a valid signature' do
      code = "
        import(\"podpis\")
        pokazl Podpis.weryfikuj(\"#{ext_pub}\", \"przelew 100 groszy\", \"#{ext_sig_high}\")
      "
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip).to eq('falsz')
    end

    it 'rejects signature with r = 0' do
      code = "
        import(\"podpis\")
        pokazl Podpis.weryfikuj(\"#{ext_pub}\", \"przelew 100 groszy\", \"#{'0' * 64}#{ext_sig_low[64..]}\")
      "
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip).to eq('falsz')
    end

    it 'rejects signature with r equal to the group order' do
      code = "
        import(\"podpis\")
        pokazl Podpis.weryfikuj(\"#{ext_pub}\", \"przelew 100 groszy\", \"#{secp_order}#{ext_sig_low[64..]}\")
      "
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip).to eq('falsz')
    end

    it 'treats the same private key as different identities per algorithm' do
      code = '
        import("podpis")
        niech priv = "1111111111111111111111111111111111111111111111111111111111111111"
        niech pub_e = Podpis.klucz_publiczny(priv)
        niech pub_k = Podpis.klucz_publiczny(priv, "secp256k1")
        niech s = Podpis.podpisz(priv, "abc", "secp256k1")
        pokazl Podpis.weryfikuj(pub_k, "abc", s)
        pokazl Podpis.weryfikuj(pub_e, "abc", s)
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip.split("\n").map(&:strip)).to eq(%w[prawda falsz])
    end
  end

  describe 'Podpis.podpisz argument validation' do
    it 'rejects non-string message' do
      code = '
        import("podpis")
        niech p = Podpis.generuj()
        Podpis.podpisz(p["prywatny"], 42)
      '
      run_command "ruby #{main_file_path} '#{code}'"
      expect(last_command_started).to have_output(/Wiadomość musi być tekstem/)
      expect(last_command_started).to have_exit_status(1)
    end

    it 'rejects invalid private key' do
      code = '
        import("podpis")
        Podpis.podpisz("nie-klucz", "abc")
      '
      run_command "ruby #{main_file_path} '#{code}'"
      expect(last_command_started).to have_output(/Niepoprawny klucz prywatny/)
      expect(last_command_started).to have_exit_status(1)
    end

    it 'rejects unknown algorithm' do
      code = '
        import("podpis")
        niech p = Podpis.generuj()
        Podpis.podpisz(p["prywatny"], "abc", "p521")
      '
      run_command "ruby #{main_file_path} '#{code}'"
      expect(last_command_started).to have_output(/Nieznany algorytm/)
      expect(last_command_started).to have_exit_status(1)
    end

    it 'requires at least two arguments' do
      code = '
        import("podpis")
        Podpis.podpisz("abc")
      '
      run_command "ruby #{main_file_path} '#{code}'"
      expect(last_command_started).to have_output(/Podpis.podpisz oczekuje 2–3 argumentów, otrzymano 1/)
      expect(last_command_started).to have_exit_status(1)
    end
  end

  describe 'Podpis.weryfikuj robustness' do
    it 'returns falsz for garbage public key' do
      code = "
        import(\"podpis\")
        pokazl Podpis.weryfikuj(\"to nie klucz\", \"r\", \"#{rfc2_sig}\")
      "
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip).to eq('falsz')
    end

    it 'returns falsz for garbage signature' do
      code = "
        import(\"podpis\")
        pokazl Podpis.weryfikuj(\"#{rfc2_pub}\", \"r\", \"xyz\")
      "
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip).to eq('falsz')
    end

    it 'returns falsz for truncated signature' do
      code = "
        import(\"podpis\")
        pokazl Podpis.weryfikuj(\"#{rfc2_pub}\", \"r\", \"#{rfc2_sig[0, 126]}\")
      "
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip).to eq('falsz')
    end

    it 'returns falsz for an all-zero signature' do
      code = "
        import(\"podpis\")
        pokazl Podpis.weryfikuj(\"#{rfc2_pub}\", \"r\", \"#{'0' * 128}\")
      "
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip).to eq('falsz')
    end

    it 'returns falsz for an off-curve secp256k1 public key' do
      code = "
        import(\"podpis\")
        pokazl Podpis.weryfikuj(\"02#{'f' * 64}\", \"przelew 100 groszy\", \"#{ext_sig_low}\")
      "
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip).to eq('falsz')
    end

    it 'returns falsz for non-string arguments' do
      code = "
        import(\"podpis\")
        pokazl Podpis.weryfikuj(nic, \"r\", \"#{rfc2_sig}\")
        pokazl Podpis.weryfikuj(\"#{rfc2_pub}\", 7, \"#{rfc2_sig}\")
        pokazl Podpis.weryfikuj(\"#{rfc2_pub}\", \"r\", prawda)
        pokazl Podpis.weryfikuj([1, 2], {\"a\": 1}, 3.5)
      "
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip.split("\n").map(&:strip)).to eq(%w[falsz falsz falsz falsz])
    end

    it 'returns falsz for an ed25519 signature checked against a secp256k1 key' do
      code = "
        import(\"podpis\")
        pokazl Podpis.weryfikuj(\"#{ext_pub}\", \"r\", \"#{rfc2_sig}\")
      "
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip).to eq('falsz')
    end

    it 'keeps the program running after many invalid inputs' do
      code = '
        import("podpis")
        niech odrzucone = 0
        niech smieci = ["", "00", "zz", "0102", "ffffffff", "nie hex wcale"]
        dla s w smieci {
          jesli !Podpis.weryfikuj(s, "m", s) { odrzucone += 1 }
        }
        pokazl odrzucone
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip).to eq('6')
    end

    it 'requires exactly three arguments' do
      code = '
        import("podpis")
        Podpis.weryfikuj("a", "b")
      '
      run_command "ruby #{main_file_path} '#{code}'"
      expect(last_command_started).to have_output(/Podpis.weryfikuj oczekuje 3 argumentów, otrzymano 2/)
      expect(last_command_started).to have_exit_status(1)
    end
  end

  describe 'Podpis.algorytm' do
    it 'detects ed25519 public keys' do
      code = "
        import(\"podpis\")
        pokazl Podpis.algorytm(\"#{rfc1_pub}\")
      "
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip.gsub(/[\\"]/, '')).to eq('ed25519')
    end

    it 'detects secp256k1 public keys' do
      code = "
        import(\"podpis\")
        pokazl Podpis.algorytm(\"#{secp_g}\")
      "
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip.gsub(/[\\"]/, '')).to eq('secp256k1')
    end

    it 'returns nic for unrecognized input' do
      code = "
        import(\"podpis\")
        pokazl Podpis.algorytm(\"abc\")
        pokazl Podpis.algorytm(\"04#{'a' * 64}\")
        pokazl Podpis.algorytm(nic)
        pokazl Podpis.algorytm(123)
      "
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip.split("\n").map(&:strip)).to eq(%w[nic nic nic nic])
    end

    it 'agrees with generuj for both algorithms' do
      code = '
        import("podpis")
        dla nazwa w Podpis.algorytmy() {
          niech p = Podpis.generuj(nazwa)
          pokazl Podpis.algorytm(p["publiczny"]) == nazwa
        }
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip.split("\n").map(&:strip)).to eq(%w[prawda prawda])
    end
  end

  describe 'Podpis.adres' do
    it 'starts with default AS prefix' do
      code = "
        import(\"podpis\")
        pokazl Wyrazenie.nowy(\"^AS\").pasuje(Podpis.adres(\"#{rfc1_pub}\"))
      "
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip).to eq('prawda')
    end

    it 'is deterministic for a given key' do
      code = "
        import(\"podpis\")
        pokazl Podpis.adres(\"#{rfc1_pub}\") == Podpis.adres(\"#{rfc1_pub}\")
      "
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip).to eq('prawda')
    end

    it 'differs for different keys' do
      code = "
        import(\"podpis\")
        pokazl Podpis.adres(\"#{rfc1_pub}\") != Podpis.adres(\"#{rfc2_pub}\")
      "
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip).to eq('prawda')
    end

    it 'uses only base58 characters after the prefix' do
      code = '
        import("podpis")
        niech a = Podpis.adres(Podpis.generuj()["publiczny"])
        niech reszta = a.wycinek(2, a.dlg() - 1)
        pokazl Wyrazenie.nowy("^[1-9A-HJ-NP-Za-km-z]+$").pasuje(reszta)
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip).to eq('prawda')
    end

    it 'works for secp256k1 keys' do
      code = "
        import(\"podpis\")
        niech a = Podpis.adres(\"#{secp_g}\")
        pokazl Wyrazenie.nowy(\"^AS\").pasuje(a)
        pokazl Podpis.czy_poprawny_adres(a)
      "
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip.split("\n").map(&:strip)).to eq(%w[prawda prawda])
    end

    it 'supports a custom prefix' do
      code = "
        import(\"podpis\")
        niech a = Podpis.adres(\"#{rfc1_pub}\", \"GRSZ\")
        pokazl Wyrazenie.nowy(\"^GRSZ\").pasuje(a)
        pokazl Podpis.czy_poprawny_adres(a, \"GRSZ\")
      "
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip.split("\n").map(&:strip)).to eq(%w[prawda prawda])
    end

    it 'binds the checksum to the prefix' do
      code = "
        import(\"podpis\")
        niech a = Podpis.adres(\"#{rfc1_pub}\", \"AS\")
        niech b = Podpis.adres(\"#{rfc1_pub}\", \"TEST\")
        pokazl a.wycinek(2, a.dlg() - 1) != b.wycinek(4, b.dlg() - 1)
        pokazl Podpis.czy_poprawny_adres(\"TEST\" + a.wycinek(2, a.dlg() - 1), \"TEST\")
      "
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip.split("\n").map(&:strip)).to eq(%w[prawda falsz])
    end

    it 'rejects an invalid public key' do
      code = '
        import("podpis")
        Podpis.adres("abcd")
      '
      run_command "ruby #{main_file_path} '#{code}'"
      expect(last_command_started).to have_output(/Niepoprawny klucz publiczny/)
      expect(last_command_started).to have_exit_status(1)
    end

    it 'rejects an off-curve secp256k1 public key' do
      code = "
        import(\"podpis\")
        Podpis.adres(\"02#{'f' * 64}\")
      "
      run_command "ruby #{main_file_path} '#{code}'"
      expect(last_command_started).to have_output(/Niepoprawny klucz publiczny/)
      expect(last_command_started).to have_exit_status(1)
    end

    it 'rejects an invalid prefix' do
      code = "
        import(\"podpis\")
        Podpis.adres(\"#{rfc1_pub}\", \"A-B\")
      "
      run_command "ruby #{main_file_path} '#{code}'"
      expect(last_command_started).to have_output(/Prefiks adresu musi mieć 1–16 znaków alfanumerycznych/)
      expect(last_command_started).to have_exit_status(1)
    end

    it 'rejects an empty prefix' do
      code = "
        import(\"podpis\")
        Podpis.adres(\"#{rfc1_pub}\", \"\")
      "
      run_command "ruby #{main_file_path} '#{code}'"
      expect(last_command_started).to have_output(/Prefiks adresu/)
      expect(last_command_started).to have_exit_status(1)
    end
  end

  describe 'Podpis.czy_poprawny_adres' do
    it 'accepts a freshly generated address' do
      code = '
        import("podpis")
        pokazl Podpis.czy_poprawny_adres(Podpis.adres(Podpis.generuj()["publiczny"]))
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip).to eq('prawda')
    end

    it 'rejects an address with a single changed character' do
      code = '
        import("podpis")
        niech a = Podpis.adres(Podpis.generuj()["publiczny"])
        niech ostatni = a.indeks(a.dlg() - 1)
        niech zamiennik = "2"
        jesli ostatni == "2" { zamiennik = "3" }
        niech zly = a.wycinek(0, a.dlg() - 2) + zamiennik
        pokazl Podpis.czy_poprawny_adres(zly)
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip).to eq('falsz')
    end

    it 'rejects an address with the wrong prefix' do
      code = "
        import(\"podpis\")
        niech a = Podpis.adres(\"#{rfc1_pub}\")
        pokazl Podpis.czy_poprawny_adres(a, \"XY\")
      "
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip).to eq('falsz')
    end

    it 'rejects truncated and extended addresses' do
      code = "
        import(\"podpis\")
        niech a = Podpis.adres(\"#{rfc1_pub}\")
        pokazl Podpis.czy_poprawny_adres(a.wycinek(0, a.dlg() - 3))
        pokazl Podpis.czy_poprawny_adres(a + \"1\")
      "
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip.split("\n").map(&:strip)).to eq(%w[falsz falsz])
    end

    it 'rejects non-base58 characters' do
      code = '
        import("podpis")
        pokazl Podpis.czy_poprawny_adres("AS0OIl000000000000000000000000")
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip).to eq('falsz')
    end

    it 'rejects non-string input and bare prefix' do
      code = '
        import("podpis")
        pokazl Podpis.czy_poprawny_adres(123)
        pokazl Podpis.czy_poprawny_adres(nic)
        pokazl Podpis.czy_poprawny_adres("AS")
        pokazl Podpis.czy_poprawny_adres("")
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip.split("\n").map(&:strip)).to eq(%w[falsz falsz falsz falsz])
    end
  end

  describe 'Integration scenarios' do
    it 'validates a batch of signed transactions and catches the forged one' do
      code = '
        import("podpis")
        niech nadawca = Podpis.generuj()
        niech odbiorca = Podpis.adres(Podpis.generuj()["publiczny"])
        niech transakcje = []
        dla niech n = 0; 5; 1 {
          niech tresc = "#{Podpis.adres(nadawca["publiczny"])}->#{odbiorca}:#{(n + 1) * 100}"
          transakcje << {"tresc": tresc, "podpis": Podpis.podpisz(nadawca["prywatny"], tresc)}
        }
        transakcje[2]["tresc"] = transakcje[2]["tresc"] + "0"
        niech poprawne = 0
        dla tx w transakcje {
          jesli Podpis.weryfikuj(nadawca["publiczny"], tx["tresc"], tx["podpis"]) { poprawne += 1 }
        }
        pokazl poprawne
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip).to eq('4')
    end

    it 'survives a JSON round-trip of signed data' do
      code = '
        import("podpis")
        import("json")
        niech k = Podpis.generuj("secp256k1")
        niech tx = {"od": Podpis.adres(k["publiczny"]), "kwota": 2500, "nonce": 1}
        niech tresc = Json.generuj(tx)
        niech paczka = Json.generuj({"tx": tresc, "podpis": Podpis.podpisz(k["prywatny"], tresc, "secp256k1"), "klucz": k["publiczny"]})
        niech odebrane = Json.parsuj(paczka)
        pokazl Podpis.weryfikuj(odebrane["klucz"], odebrane["tx"], odebrane["podpis"])
        pokazl Podpis.czy_poprawny_adres(Json.parsuj(odebrane["tx"])["od"])
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip.split("\n").map(&:strip)).to eq(%w[prawda prawda])
    end

    it 'signs a digest of a block header' do
      code = '
        import("podpis")
        import("digest")
        niech gornik = Podpis.z_ziarna("gornik-1")
        niech naglowek = "wysokosc=1;poprzedni=00;merkle=" + Digest.sha256("tx1tx2")
        niech hash = Digest.sha256(naglowek)
        niech s = Podpis.podpisz(gornik["prywatny"], hash)
        pokazl Podpis.weryfikuj(gornik["publiczny"], Digest.sha256(naglowek), s)
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip).to eq('prawda')
    end

    it 'works inside a user-defined class' do
      code = '
        import("podpis")
        klasa Portfel {
          funkcja konstruktor(ziarno) {
            niech @klucze = Podpis.z_ziarna(ziarno)
          }
          funkcja adres() {
            zwroc Podpis.adres(@klucze["publiczny"])
          }
          funkcja podpisz(tresc) {
            zwroc Podpis.podpisz(@klucze["prywatny"], tresc)
          }
          funkcja publiczny() {
            zwroc @klucze["publiczny"]
          }
        }
        niech p = Portfel.nowy("portfel-testowy")
        niech s = p.podpisz("abc")
        pokazl Podpis.weryfikuj(p.publiczny(), "abc", s)
        pokazl Podpis.czy_poprawny_adres(p.adres())
      '
      run_command_and_stop "ruby #{main_file_path} '#{code}'"
      expect(last_command_started.output.strip.split("\n").map(&:strip)).to eq(%w[prawda prawda])
    end
  end
end