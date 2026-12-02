# frozen_string_literal: true

require_relative './czas'
require_relative './mat'
require_relative './plik'
require_relative './json'
require_relative './csv'
require_relative './socket'
require_relative './http'
require_relative './digest'
require_relative './secure_random'
require_relative './podpis'
require_relative './szyfr'
require_relative './obietnica' 
require_relative './wyrazenie'

module AlexScript
  module Native
    def self.setup!
      # Register native class definitions
      CzasLibrary.register
      MatLibrary.register
      PlikLibrary.register
      JsonLibrary.register
      CsvLibrary.register
      SocketLibrary.register
      HttpLibrary.register
      DigestLibrary.register
      SecureRandomLibrary.register
      PodpisLibrary.register
      SzyfrLibrary.register

      # Obietnica — always available, part of the async core.
      # register the class definition once at startup; Environment.new picks
      # it up via the bootstrap path (see Environment#initialize changes).
      AlexScript::Native::ObietnicaLibrary.register!

      # Wyrazenie and Dopasowanie classes are always available just like Obietnica 
      AlexScript::Native::WyrazenieLibrary.register!

      # Register importable library names
      # Maps import("czas") → register Czas class into caller's environment
      Utils::NativeClassRegistry.register_library('czas') do |env|
        Utils::NativeClassRegistry.register_into_env('Czas', env)
      end

      Utils::NativeClassRegistry.register_library('mat') do |env|
        Utils::NativeClassRegistry.register_into_env('Mat', env)
      end

      Utils::NativeClassRegistry.register_library('plik') do |env|
        Utils::NativeClassRegistry.register_into_env('Plik', env)
      end

      Utils::NativeClassRegistry.register_library('json') do |env|
        Utils::NativeClassRegistry.register_into_env('Json', env)
      end
 
      Utils::NativeClassRegistry.register_library('csv') do |env|
        Utils::NativeClassRegistry.register_into_env('Csv', env)
      end

      Utils::NativeClassRegistry.register_library('socket') do |env|
        Utils::NativeClassRegistry.register_into_env('SocketTcp', env)
        Utils::NativeClassRegistry.register_into_env('SerwerTcp', env)
        Utils::NativeClassRegistry.register_into_env('SocketUdp', env)
        Utils::NativeClassRegistry.register_into_env('Socket', env)
      end

      Utils::NativeClassRegistry.register_library('http') do |env|
        Utils::NativeClassRegistry.register_into_env('Http', env)
      end

      Utils::NativeClassRegistry.register_library('digest') do |env|
        Utils::NativeClassRegistry.register_into_env('Digest', env)
      end
 
      Utils::NativeClassRegistry.register_library('securerandom') do |env|
        Utils::NativeClassRegistry.register_into_env('SecureRandom', env)
      end

      Utils::NativeClassRegistry.register_library('podpis') do |env|
        Utils::NativeClassRegistry.register_into_env('Podpis', env)
      end

      Utils::NativeClassRegistry.register_library('szyfr') do |env|
        Utils::NativeClassRegistry.register_into_env('Szyfr', env)
      end
    end
  end
end
