# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# Integration specs (rails T4): the app against a running fake Google over
# real HTTP, in a process of their own. No WebMock and no test gem group
# (the gate runs this with BUNDLE_WITHOUT=test), so the app loads only what
# it requires itself, as in production: a library it uses but never
# requires fails here (calendar B1), where WebMock had loaded it for the
# unit specs. No SimpleCov either: coverage is the unit run's (rails V2).
#
# The fake is this run's own: built from fixtures/, started on a free port
# before the app boots (GOOGLE_* are read at boot), stopped at exit. So the
# run needs no process-compose and never meets another checkout's fake.
require 'socket'

module IntegrationHelper
  FIXTURES = ::File.expand_path('../../fixtures', __dir__)
  public_constant :FIXTURES

  BOOT_SECONDS = 10
  public_constant :BOOT_SECONDS

  module_function

  # The IPv4 loopback address the fake binds (fixtures src/main.rs).
  def host = ::Socket.ip_address_list.find(&:ipv4_loopback?).ip_address

  # A port nothing listens on now.
  def free_port = ::TCPServer.open(host, 0) { |server| server.addr[1] }

  # Builds the fake and starts it on the port; its pid.
  def start_fake(port)
    manifest = ::File.join(::IntegrationHelper::FIXTURES, 'Cargo.toml')
    ::Kernel.system('cargo', 'build', '--release', '--quiet', '--manifest-path', manifest, exception: true)
    ::ENV['FAKE_GOOGLE_PORT'] = port.to_s
    ::ENV['FAKE_GOOGLE_LATENCY_MS'] = '0'
    ::Process.spawn(::File.join(::IntegrationHelper::FIXTURES, 'target/release/fake-google'), out: ::File::NULL)
  end

  # Waits until the port accepts a connection; aborts after BOOT_SECONDS.
  def await(port, deadline = now + ::IntegrationHelper::BOOT_SECONDS)
    ::TCPSocket.new(host, port).close
  rescue ::SystemCallError
    ::Kernel.abort("integration: no fake Google on #{port}") if now > deadline
    ::Kernel.sleep(0.1)
    retry
  end

  # Monotonic seconds.
  def now = ::Process.clock_gettime(::Process::CLOCK_MONOTONIC)

  # Stops the fake.
  def stop(pid)
    ::Process.kill('TERM', pid)
    ::Process.wait(pid)
  end
end

port = ::IntegrationHelper.free_port
pid = ::IntegrationHelper.start_fake(port)
::Kernel.at_exit { ::IntegrationHelper.stop(pid) }
::IntegrationHelper.await(port)

::ENV['GOOGLE_API_BASE'] = ::ENV['GOOGLE_OAUTH_BASE'] = "http://#{::IntegrationHelper.host}:#{port}"
::ENV['RAILS_ENV'] = 'test'
require_relative '../config/environment'

# The run is honest only without WebMock: it would load Net::HTTP for the app.
::Kernel.abort('integration: WebMock is loaded; run with BUNDLE_WITHOUT=test') if defined?(::WebMock)
