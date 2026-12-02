require 'aruba/rspec'

RSpec.describe 'Method calls on literals bind tightest', type: :aruba do
  let(:main_file_path) { File.expand_path('../../lib/alexscript.rb', File.dirname(__FILE__)) }

  def wynik(code)
    run_command_and_stop "ruby #{main_file_path} '#{code}'"
    last_command_started.output.strip.gsub(/[\\"]/, '')
  end

  it 'allows a comparison after a method call on a string literal' do
    expect(wynik('pokazl "abc".dlg() == 3')).to eq('prawda')
  end

  it 'applies the call to the literal, not to the whole sum' do
    expect(wynik('pokazl 1 + [1, 2].dlg()')).to eq('3')
    expect(wynik('pokazl "ab" + "cd".duzymi()')).to eq('abCD')
  end

  it 'respects arithmetic precedence around literal calls' do
    expect(wynik('pokazl "x".dlg() + "yy".dlg() * 2')).to eq('5')
  end

  it 'works in declarations' do
    expect(wynik('niech x = "abc".dlg() == 3
      pokazl x')).to eq('prawda')
  end

  it 'keeps chained calls on literals and groupings' do
    expect(wynik('pokazl [3, 1, 2].sortuj().zlacz("-")
      pokazl (42).typ()
      pokazl ({"a": 1}).klucze()')).to eq("1-2-3\ncalkowita\n[a]")
  end
end
