# frozen_string_literal: true

# lib/alexscript/native/szyfr.rb
#
# Native binding for authenticated symmetric encryption via Ruby's OpenSSL.
# Exposed as AlexScript's Szyfr class — purely static.
#
#   Szyfr.klucz_z_hasla(haslo, sol_hex)            → 32-byte key (hex), scrypt N=2^15 r=8 p=1
#   Szyfr.klucz_z_hasla(haslo, sol_hex, n, r, p)   → same with explicit parameters
#   Szyfr.losowa_sol()                             → 16 random bytes (hex)
#   Szyfr.szyfruj(klucz_hex, tekst)                → hex: nonce 12B | ciphertext | tag 16B
#   Szyfr.odszyfruj(klucz_hex, szyfrogram_hex)     → text; raises on a wrong key or tampering
#
# AES-256-GCM with a fresh random 96-bit nonce per message. Decryption verifies
# the tag before returning anything, so a wrong password and a modified file
# fail the same way and never yield garbage.

require 'openssl'
require 'securerandom'

module AlexScript
  module Native
    module SzyfrLibrary
      DLUGOSC_NONCE = 12
      DLUGOSC_TAGU = 16
      DOMYSLNE_N = 1 << 15
      DOMYSLNE_R = 8
      DOMYSLNE_P = 1

      def self.register
        Utils::NativeClassRegistry.define_class('Szyfr',
          constructor: ->(*) {
            raise 'Szyfr jest klasą statyczną — użyj Szyfr.szyfruj(), Szyfr.odszyfruj() itd.'
          },
          methods: {},
          static_methods: build_static_methods,
          static_vars: {}
        )
      end

      def self.build_static_methods
        methods = {}

        methods['losowa_sol'] = ->(*args) {
          raise 'Szyfr.losowa_sol nie przyjmuje argumentów' unless args.empty?

          SecureRandom.random_bytes(16).unpack1('H*')
        }

        methods['klucz_z_hasla'] = ->(*args) {
          unless [2, 5].include?(args.size)
            raise "Szyfr.klucz_z_hasla oczekuje 2 albo 5 argumentów, otrzymano #{args.size}"
          end

          haslo, sol = args
          n, r, p = args.size == 5 ? args[2, 3] : [DOMYSLNE_N, DOMYSLNE_R, DOMYSLNE_P]
          raise 'Hasło musi być niepustym tekstem' unless haslo.is_a?(String) && !haslo.empty?
          raise 'Sól musi być tekstem szesnastkowym o długości co najmniej 16 bajtów' unless hex?(sol) && sol.size >= 32
          raise 'Parametr n musi być potęgą dwójki z zakresu 2^10–2^20' unless n.is_a?(Integer) && n.between?(1 << 10, 1 << 20) && (n & (n - 1)).zero?
          raise 'Parametr r musi mieścić się w zakresie 1–32' unless r.is_a?(Integer) && r.between?(1, 32)
          raise 'Parametr p musi mieścić się w zakresie 1–16' unless p.is_a?(Integer) && p.between?(1, 16)

          OpenSSL::KDF.scrypt(haslo, salt: [sol].pack('H*'), N: n, r: r, p: p, length: 32).unpack1('H*')
        }

        methods['szyfruj'] = ->(*args) {
          raise "Szyfr.szyfruj oczekuje 2 argumentów, otrzymano #{args.size}" unless args.size == 2

          klucz, tekst = args
          raise 'Klucz musi mieć 32 bajty zapisane szesnastkowo' unless hex?(klucz) && klucz.size == 64
          raise 'Dane do zaszyfrowania muszą być tekstem' unless tekst.is_a?(String)

          szyfr = OpenSSL::Cipher.new('aes-256-gcm').encrypt
          szyfr.key = [klucz].pack('H*')
          nonce = SecureRandom.random_bytes(DLUGOSC_NONCE)
          szyfr.iv = nonce
          szyfr.auth_data = ''
          tresc = szyfr.update(tekst.b) + szyfr.final
          (nonce + tresc + szyfr.auth_tag(DLUGOSC_TAGU)).unpack1('H*')
        }

        methods['odszyfruj'] = ->(*args) {
          raise "Szyfr.odszyfruj oczekuje 2 argumentów, otrzymano #{args.size}" unless args.size == 2

          klucz, szyfrogram = args
          raise 'Klucz musi mieć 32 bajty zapisane szesnastkowo' unless hex?(klucz) && klucz.size == 64
          unless hex?(szyfrogram) && szyfrogram.size >= 2 * (DLUGOSC_NONCE + DLUGOSC_TAGU)
            raise 'Szyfrogram jest uszkodzony'
          end

          bajty = [szyfrogram].pack('H*')
          nonce = bajty[0, DLUGOSC_NONCE]
          tag = bajty[-DLUGOSC_TAGU..]
          tresc = bajty[DLUGOSC_NONCE...-DLUGOSC_TAGU]
          szyfr = OpenSSL::Cipher.new('aes-256-gcm').decrypt
          szyfr.key = [klucz].pack('H*')
          szyfr.iv = nonce
          szyfr.auth_tag = tag
          szyfr.auth_data = ''
          begin
            wynik = szyfr.update(tresc) + szyfr.final
          rescue OpenSSL::Cipher::CipherError
            raise 'Nie udało się odszyfrować: zły klucz albo zmienione dane'
          end
          tekst = wynik.force_encoding(Encoding::UTF_8)
          raise 'Odszyfrowane dane nie są poprawnym tekstem UTF-8' unless tekst.valid_encoding?

          tekst
        }

        methods
      end

      def self.hex?(wartosc)
        wartosc.is_a?(String) && wartosc.match?(/\A(?:[0-9a-fA-F]{2})*\z/)
      end
    end
  end
end
