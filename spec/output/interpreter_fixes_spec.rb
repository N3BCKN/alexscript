require 'aruba/rspec'

RSpec.describe 'Interpreter fixes found while building Welfe', type: :aruba do
  let(:main_file_path) { File.expand_path('../../lib/alexscript.rb', File.dirname(__FILE__)) }

  def blad(code)
    run_command "ruby #{main_file_path} '#{code}'"
    stop_all_commands
    last_command_started.output
  end

  def wynik(code)
    run_command_and_stop "ruby #{main_file_path} '#{code}'"
    last_command_started.output.strip.gsub(/[\\"]/, '')
  end

  describe 'lambda implicit return' do
    it 'returns the value of an index expression body' do
      expect(wynik('pokazl [[5, 6]].mapuj(fn(q) { q[0] })')).to eq('[5]')
      expect(wynik('niech f = fn(o) { o["a"] }
        pokazl f({"a": 7})')).to eq('7')
    end

    it 'returns the value of an indexed method call body' do
      expect(wynik('klasa A { funkcja l() { zwroc [1, 2, 3] } }
        pokazl [[A.nowy(), 2]].mapuj(fn(q) { q[0].l()[q[1]] })')).to eq('[3]')
    end
  end

  describe 'for-each loop variable scope' do
    it 'does not overwrite an outer variable from inside a function' do
      expect(wynik('niech x = "moje"
        funkcja f() { dla x w [7, 8] { } }
        f()
        pokazl x')).to eq('moje')
    end

    it 'does not overwrite an outer variable with an object loop either' do
      expect(wynik('niech k = "klucz"
        niech v = "wartosc"
        funkcja f() { dla k, v w {"a": 1} { } }
        f()
        pokazl k + " " + v')).to eq('klucz wartosc')
    end

    it 'still lets the body update outer variables explicitly' do
      expect(wynik('niech suma = 0
        dla x w [1, 2, 3] { suma += x }
        pokazl suma')).to eq('6')
    end
  end

  describe 'rzuc Klasa.nowy(...)' do
    it 'runs the constructor, keeping custom fields' do
      expect(wynik('klasa BladHTTP < WyjatekPodstawowy {
          funkcja konstruktor(wiadomosc, kod) {
            super(wiadomosc)
            niech @kod = kod
          }
          funkcja kod() { zwroc @kod }
        }
        proba { rzuc BladHTTP.nowy("Not Found", 404) } zlap (e : BladHTTP) { pokazl e["instancja"].kod() }')).to eq('404')
    end

    it 'still reports a non-exception class' do
      run_command "ruby #{main_file_path} 'klasa X {}
        rzuc X.nowy()'"
      stop_all_commands
      expect(last_command_started).to have_output(/Klasa X nie jest wyjątkiem/)
    end
  end

  describe 'wyjscie(n)' do
    it 'ends the program with the given exit code and no error message' do
      run_command "ruby #{main_file_path} 'pokazl \"przed\"\nwyjscie(3)\npokazl \"po\"'"
      stop_all_commands
      expect(last_command_started).to have_exit_status(3)
      expect(last_command_started.output).to include('przed')
      expect(last_command_started.output).not_to include('po')
      expect(last_command_started.output).not_to include('BladWykonania')
    end

    it 'exits with 0 without an argument' do
      run_command "ruby #{main_file_path} 'wyjscie()'"
      stop_all_commands
      expect(last_command_started).to have_exit_status(0)
    end

    it 'is not caught by proba and works inside zlap' do
      run_command "ruby #{main_file_path} 'proba { wyjscie(4) } zlap (e) { pokazl \"zlapane\" }'"
      stop_all_commands
      expect(last_command_started).to have_exit_status(4)
      expect(last_command_started.output).not_to include('zlapane')
      run_command "ruby #{main_file_path} 'proba { rzuc \"x\" } zlap (e) { wyjscie(5) }'"
      stop_all_commands
      expect(last_command_started).to have_exit_status(5)
      expect(last_command_started.output).not_to include('BladWykonania')
    end
  end

  describe 'napis.dlg_bajtow()' do
    it 'counts UTF-8 bytes, not characters' do
      expect(wynik('pokazl "żółw".dlg()
        pokazl "żółw".dlg_bajtow()
        pokazl "abc".dlg_bajtow()')).to eq("4\n7\n3")
    end
  end

  describe 'call target resolution' do
    it 'lets a module call its own function even if the importing program has a same-named variable' do
      write_file('lib.as', "modul Lib {\n  funkcja adres(x) { zwroc x * 2 }\n  funkcja uzyj(x) { zwroc adres(x) }\n}\n")
      write_file('main.as', "import(\"./lib\")\nniech adres = \"zmienna\"\npokazl Lib::uzyj(21)\n")
      run_command_and_stop "ruby #{main_file_path} main.as"
      expect(last_command_started.output.strip).to eq('42')
    end

    it 'still lets a nearer variable holding a lambda shadow an outer function' do
      expect(wynik('funkcja g() { zwroc 7 }
        funkcja h() {
          niech g = fn() { 99 }
          zwroc g()
        }
        pokazl g()
        pokazl h()')).to eq("7\n99")
    end

    it 'reports calling a nearer non-function variable' do
      expect(blad('niech x = 5
        x()')).to include('Niepoprawna wartosc funkcji dla x')
    end
  end
end