# frozen_string_literal: true

# lib/alexscript/native/podpis.rb
#
# Native binding for asymmetric digital signatures via Ruby's OpenSSL.
# Exposed as AlexScript's Podpis class — purely static.
#
# Supported algorithms:
#   ed25519   (default) — private 32 B, public 32 B, signature 64 B
#   secp256k1           — private 32 B, public 33 B (compressed), signature 64 B (r||s, low-S)
#
# Every key and signature crosses the language boundary as a lowercase hex string.
#
#   Podpis.generuj()                              → {"algorytm", "prywatny", "publiczny"}
#   Podpis.generuj(algorytm)
#   Podpis.z_ziarna(ziarno) / (ziarno, algorytm)  → deterministic key pair
#   Podpis.klucz_publiczny(prywatny) / (prywatny, algorytm)
#   Podpis.podpisz(prywatny, wiadomosc) / (prywatny, wiadomosc, algorytm)
#   Podpis.weryfikuj(publiczny, wiadomosc, podpis) → bool, never raises on bad input
#   Podpis.algorytm(publiczny)                     → "ed25519" | "secp256k1" | nic
#   Podpis.adres(publiczny) / (publiczny, prefiks) → prefix + base58(hash160ish + checksum)
#   Podpis.czy_poprawny_adres(adres) / (adres, prefiks)

require 'openssl'
require 'securerandom'

module AlexScript
  module Native
    module PodpisLibrary
      ED25519   = 'ed25519'
      SECP256K1 = 'secp256k1'
      ALGORITHMS = [ED25519, SECP256K1].freeze
      DEFAULT_ALGORITHM = ED25519
      DEFAULT_PREFIX = 'AS'

      # Fixed DER prefixes for raw Ed25519 keys (RFC 8410)
      ED25519_PKCS8_PREFIX = ['302e020100300506032b657004220420'].pack('H*').freeze
      ED25519_SPKI_PREFIX  = ['302a300506032b6570032100'].pack('H*').freeze

      SECP256K1_ORDER = OpenSSL::BN.new(
        'FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141', 16
      ).freeze
      SECP256K1_HALF_ORDER = (SECP256K1_ORDER.to_i >> 1)

      # Edwards25519 arithmetic, used only for the strict checks OpenSSL skips.
      ED_P = 2**255 - 19
      ED_L = 2**252 + 27742317777372353535851937790883648493
      ED_D = (-121665 * 121666.pow(ED_P - 2, ED_P)) % ED_P
      ED_SQRT_M1 = 2.pow((ED_P - 1) / 4, ED_P)
      ED_ZERO = [0, 1].freeze

      BASE58_ALPHABET = '123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz'
      ADDRESS_PAYLOAD_BYTES = 20
      ADDRESS_CHECKSUM_BYTES = 4
      PREFIX_PATTERN = /\A[A-Za-z0-9]{1,16}\z/

      class InvalidInput < StandardError; end

      def self.register
        Utils::NativeClassRegistry.define_class('Podpis',
          constructor: ->(*) {
            raise 'Podpis jest klasą statyczną — użyj Podpis.generuj(), Podpis.podpisz() itd.'
          },
          methods: {},
          static_methods: build_static_methods,
          static_vars: {
            'DOMYSLNY_ALGORYTM' => DEFAULT_ALGORITHM,
            'DOMYSLNY_PREFIKS'  => DEFAULT_PREFIX
          }
        )
      end

      def self.build_static_methods
        methods = {}

        methods['algorytmy'] = ->(*args) {
          check_arity!('algorytmy', args, 0, 0)
          available_algorithms
        }

        methods['generuj'] = ->(*args) {
          check_arity!('generuj', args, 0, 1)
          algo = resolve_algorithm(args[0])
          key_pair(algo, random_private_key(algo))
        }

        methods['z_ziarna'] = ->(*args) {
          check_arity!('z_ziarna', args, 1, 2)
          seed = args[0]
          raise 'Ziarno musi być niepustym tekstem' unless seed.is_a?(String) && !seed.empty?

          algo = resolve_algorithm(args[1])
          key_pair(algo, private_key_from_seed(algo, seed))
        }

        methods['klucz_publiczny'] = ->(*args) {
          check_arity!('klucz_publiczny', args, 1, 2)
          algo = resolve_algorithm(args[1])
          priv = parse_private_key!(algo, args[0])
          public_key_hex(algo, priv)
        }

        methods['podpisz'] = ->(*args) {
          check_arity!('podpisz', args, 2, 3)
          message = args[1]
          raise 'Wiadomość musi być tekstem' unless message.is_a?(String)

          algo = resolve_algorithm(args[2])
          priv = parse_private_key!(algo, args[0])
          sign(algo, priv, message)
        }

        methods['weryfikuj'] = ->(*args) {
          check_arity!('weryfikuj', args, 3, 3)
          verify(*args)
        }

        methods['algorytm'] = ->(*args) {
          check_arity!('algorytm', args, 1, 1)
          detect_algorithm(args[0])
        }

        methods['adres'] = ->(*args) {
          check_arity!('adres', args, 1, 2)
          prefix = resolve_prefix(args[1])
          pub = args[0]
          algo = detect_algorithm(pub)
          raise 'Niepoprawny klucz publiczny' unless algo && valid_public_key?(algo, hex_to_bytes(pub))

          build_address(hex_to_bytes(pub), prefix)
        }

        methods['czy_poprawny_adres'] = ->(*args) {
          check_arity!('czy_poprawny_adres', args, 1, 2)
          prefix = resolve_prefix(args[1])
          valid_address?(args[0], prefix)
        }

        methods
      end

      # ─── Argument handling ───────────────────────────────────

      def self.check_arity!(name, args, min, max)
        return if args.size.between?(min, max)

        expected = min == max ? min.to_s : "#{min}–#{max}"
        raise "Podpis.#{name} oczekuje #{expected} argumentów, otrzymano #{args.size}"
      end

      def self.resolve_algorithm(name)
        return DEFAULT_ALGORITHM if name.nil?
        raise 'Nazwa algorytmu musi być tekstem' unless name.is_a?(String)

        algo = name.downcase
        unless ALGORITHMS.include?(algo)
          raise "Nieznany algorytm '#{name}' — dostępne: #{ALGORITHMS.join(', ')}"
        end
        if algo == SECP256K1 && !secp256k1_available?
          raise 'Algorytm secp256k1 nie jest dostępny w tej wersji OpenSSL'
        end

        algo
      end

      def self.resolve_prefix(prefix)
        return DEFAULT_PREFIX if prefix.nil?
        unless prefix.is_a?(String) && prefix.match?(PREFIX_PATTERN)
          raise 'Prefiks adresu musi mieć 1–16 znaków alfanumerycznych'
        end

        prefix
      end

      def self.secp256k1_available?
        return @secp256k1_available unless @secp256k1_available.nil?

        @secp256k1_available = OpenSSL::PKey::EC.builtin_curves.any? { |c| c[0] == SECP256K1 }
      end

      def self.available_algorithms
        ALGORITHMS.select { |a| a != SECP256K1 || secp256k1_available? }
      end

      def self.hex?(value, bytes = nil)
        return false unless value.is_a?(String) && value.match?(/\A(?:[0-9a-fA-F]{2})+\z/)

        bytes.nil? || value.length == bytes * 2
      end

      def self.hex_to_bytes(hex)
        [hex].pack('H*')
      end

      def self.bytes_to_hex(bytes)
        bytes.unpack1('H*')
      end

      # ─── Keys ────────────────────────────────────────────────

      def self.random_private_key(algo)
        loop do
          candidate = SecureRandom.random_bytes(32)
          return candidate if valid_private_scalar?(algo, candidate)
        end
      end

      # Deterministic derivation: SHA-256 of the seed, rehashed until it is a
      # valid scalar. Not a password KDF — the seed must already carry entropy.
      def self.private_key_from_seed(algo, seed)
        candidate = OpenSSL::Digest::SHA256.digest("alexscript-podpis:#{algo}:#{seed}")
        candidate = OpenSSL::Digest::SHA256.digest(candidate) until valid_private_scalar?(algo, candidate)
        candidate
      end

      def self.valid_private_scalar?(algo, bytes)
        return true if algo == ED25519

        n = OpenSSL::BN.new(bytes, 2)
        n > 0 && n < SECP256K1_ORDER
      end

      def self.parse_private_key!(algo, hex)
        raise 'Niepoprawny klucz prywatny — oczekiwano 64 znaków hex' unless hex?(hex, 32)

        bytes = hex_to_bytes(hex)
        raise 'Niepoprawny klucz prywatny — wartość spoza zakresu krzywej' unless valid_private_scalar?(algo, bytes)

        bytes
      end

      def self.key_pair(algo, priv)
        {
          'algorytm'  => algo,
          'prywatny'  => bytes_to_hex(priv),
          'publiczny' => public_key_hex(algo, priv)
        }
      end

      def self.public_key_hex(algo, priv)
        case algo
        when ED25519
          bytes_to_hex(ed25519_private_pkey(priv).public_to_der[-32..])
        when SECP256K1
          bytes_to_hex(secp256k1_public_point(priv).to_octet_string(:compressed))
        end
      end

      def self.ed25519_private_pkey(priv)
        OpenSSL::PKey.read(ED25519_PKCS8_PREFIX + priv)
      end

      # Parsing DER costs ~0.55 ms with OpenSSL 3 (the decoder tries several
      # formats) while verifying costs ~0.1 ms, so parsed keys are cached.
      # Bounded: the oldest half is dropped when the cache is full.
      ED25519_CACHE_LIMIT = 20_000

      def self.ed25519_public_pkey(pub)
        @ed25519_cache ||= {}
        klucz = @ed25519_cache[pub]
        return klucz if klucz

        klucz = OpenSSL::PKey.read(ED25519_SPKI_PREFIX + pub)
        if @ed25519_cache.size >= ED25519_CACHE_LIMIT
          @ed25519_cache.keys.first(ED25519_CACHE_LIMIT / 2).each { |k| @ed25519_cache.delete(k) }
        end
        @ed25519_cache[pub.dup.freeze] = klucz
      end

      def self.secp256k1_group
        @secp256k1_group ||= OpenSSL::PKey::EC::Group.new(SECP256K1)
      end

      def self.secp256k1_public_point(priv)
        secp256k1_group.generator.mul(OpenSSL::BN.new(priv, 2))
      end

      def self.secp256k1_private_pkey(priv)
        point = secp256k1_public_point(priv)
        asn = OpenSSL::ASN1::Sequence([
          OpenSSL::ASN1::Integer(1),
          OpenSSL::ASN1::OctetString(priv),
          OpenSSL::ASN1::ObjectId(SECP256K1, 0, :EXPLICIT),
          OpenSSL::ASN1::BitString(point.to_octet_string(:uncompressed), 1, :EXPLICIT)
        ])
        OpenSSL::PKey::EC.new(asn.to_der)
      end

      def self.secp256k1_public_pkey(pub)
        point = OpenSSL::PKey::EC::Point.new(secp256k1_group, OpenSSL::BN.new(pub, 2))
        asn = OpenSSL::ASN1::Sequence([
          OpenSSL::ASN1::Sequence([
            OpenSSL::ASN1::ObjectId('id-ecPublicKey'),
            OpenSSL::ASN1::ObjectId(SECP256K1)
          ]),
          OpenSSL::ASN1::BitString(point.to_octet_string(:uncompressed))
        ])
        OpenSSL::PKey::EC.new(asn.to_der)
      end

      def self.detect_algorithm(pub)
        return nil unless pub.is_a?(String)

        if hex?(pub, 32)
          ED25519
        elsif hex?(pub, 33) && pub.start_with?('02', '03') && secp256k1_available?
          SECP256K1
        end
      end

      def self.valid_public_key?(algo, pub)
        case algo
        when ED25519
          return false if ed25519_maly_rzad_lub_niekanoniczny?(pub)

          ed25519_public_pkey(pub)
        when SECP256K1 then secp256k1_public_pkey(pub)
        end
        true
      rescue OpenSSL::OpenSSLError, ArgumentError
        false
      end

      # ─── Sign / verify ───────────────────────────────────────

      def self.sign(algo, priv, message)
        data = message.b
        case algo
        when ED25519
          bytes_to_hex(ed25519_private_pkey(priv).sign(nil, data))
        when SECP256K1
          der = secp256k1_private_pkey(priv).sign('SHA256', data)
          r, s = OpenSSL::ASN1.decode(der).value.map { |v| v.value.to_i }
          s = SECP256K1_ORDER.to_i - s if s > SECP256K1_HALF_ORDER # low-S normalization
          format('%064x%064x', r, s)
        end
      end

      def self.verify(pub, message, signature)
        algo = detect_algorithm(pub)
        return false unless algo && message.is_a?(String) && hex?(signature, 64)

        pub_bytes = hex_to_bytes(pub)
        sig_bytes = hex_to_bytes(signature)
        data = message.b

        case algo
        when ED25519
          return false unless ed25519_scisle_poprawny?(pub_bytes, sig_bytes)

          ed25519_public_pkey(pub_bytes).verify(nil, sig_bytes, data)
        when SECP256K1
          r = OpenSSL::BN.new(sig_bytes[0, 32], 2)
          s = OpenSSL::BN.new(sig_bytes[32, 32], 2)
          return false if r.zero? || s.zero? || r >= SECP256K1_ORDER
          return false if s.to_i > SECP256K1_HALF_ORDER # reject malleable high-S

          der = OpenSSL::ASN1::Sequence([OpenSSL::ASN1::Integer(r), OpenSSL::ASN1::Integer(s)]).to_der
          secp256k1_public_pkey(pub_bytes).verify('SHA256', der, data)
        end
      rescue OpenSSL::OpenSSLError, ArgumentError
        false
      end

      # ─── Strict Ed25519 ──────────────────────────────────
      #
      # OpenSSL already rejects S >= L, but accepts public keys and R values of
      # small order: for the identity key, R = identity and S = 0 "verifies" any
      # message. Strict mode rejects non-canonical encodings and every point P
      # with [8]P = identity, and checks S < L itself, so the rules do not depend
      # on the OpenSSL version.

      def self.ed25519_scisle_poprawny?(pub, sig)
        return false if ed25519_maly_rzad_lub_niekanoniczny?(pub)
        return false if ed25519_maly_rzad_lub_niekanoniczny?(sig[0, 32])

        sig[32, 32].reverse.unpack1('H*').to_i(16) < ED_L
      end

      def self.ed25519_maly_rzad_lub_niekanoniczny?(kodowanie)
        punkt = ed25519_dekoduj(kodowanie)
        return true if punkt.nil?

        3.times { punkt = ed25519_dodaj(punkt, punkt) }
        punkt == ED_ZERO
      end

      # RFC 8032 §5.1.3, returning nil for any non-canonical or invalid encoding.
      def self.ed25519_dekoduj(kodowanie)
        return nil unless kodowanie.bytesize == 32

        bajty = kodowanie.bytes
        znak = bajty[31] >> 7
        bajty[31] &= 0x7f
        y = bajty.reverse.pack('C*').unpack1('H*').to_i(16)
        return nil if y >= ED_P

        u = (y * y - 1) % ED_P
        v = (ED_D * y * y + 1) % ED_P
        x2 = u * v.pow(ED_P - 2, ED_P) % ED_P
        x = x2.pow((ED_P + 3) / 8, ED_P)
        x = x * ED_SQRT_M1 % ED_P unless (x * x - x2) % ED_P == 0
        return nil unless (x * x - x2) % ED_P == 0
        return nil if x.zero? && znak == 1

        x = ED_P - x if (x & 1) != znak
        [x, y]
      end

      def self.ed25519_dodaj(a, b)
        x1, y1 = a
        x2, y2 = b
        t = ED_D * x1 * x2 * y1 * y2 % ED_P
        x3 = (x1 * y2 + y1 * x2) * (1 + t).pow(ED_P - 2, ED_P) % ED_P
        y3 = (y1 * y2 + x1 * x2) * (1 - t).pow(ED_P - 2, ED_P) % ED_P
        [x3, y3]
      end

      # ─── Addresses ───────────────────────────────────────────

      def self.build_address(pub_bytes, prefix)
        payload = OpenSSL::Digest::SHA256.digest(pub_bytes)[0, ADDRESS_PAYLOAD_BYTES]
        prefix + base58_encode(payload + address_checksum(prefix, payload))
      end

      def self.address_checksum(prefix, payload)
        first = OpenSSL::Digest::SHA256.digest(prefix + payload)
        OpenSSL::Digest::SHA256.digest(first)[0, ADDRESS_CHECKSUM_BYTES]
      end

      def self.valid_address?(address, prefix)
        return false unless address.is_a?(String) && address.start_with?(prefix)

        raw = base58_decode(address[prefix.length..])
        return false unless raw && raw.bytesize == ADDRESS_PAYLOAD_BYTES + ADDRESS_CHECKSUM_BYTES

        payload = raw[0, ADDRESS_PAYLOAD_BYTES]
        checksum = raw[ADDRESS_PAYLOAD_BYTES, ADDRESS_CHECKSUM_BYTES]
        OpenSSL.fixed_length_secure_compare(checksum, address_checksum(prefix, payload))
      end

      def self.base58_encode(bytes)
        number = bytes.unpack1('H*').to_i(16)
        encoded = +''
        while number.positive?
          number, rem = number.divmod(58)
          encoded.prepend(BASE58_ALPHABET[rem])
        end
        leading_zeros = bytes.each_byte.take_while(&:zero?).size
        ('1' * leading_zeros) + encoded
      end

      def self.base58_decode(text)
        return nil if text.empty?

        number = 0
        text.each_char do |ch|
          idx = BASE58_ALPHABET.index(ch)
          return nil unless idx

          number = number * 58 + idx
        end
        hex = number.zero? ? '' : number.to_s(16)
        hex = "0#{hex}" if hex.length.odd?
        leading_ones = text.each_char.take_while { |c| c == '1' }.size
        ("\x00" * leading_ones).b + [hex].pack('H*')
      end
    end
  end
end