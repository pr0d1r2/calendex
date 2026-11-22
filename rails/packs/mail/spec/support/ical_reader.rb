# frozen_string_literal: true

# SPDX-License-Identifier: MIT
# A strict RFC 5545 reader for the mail specs (mail:V1). The Gemfile holds
# no iCalendar gem, so this reads what a calendar client reads: CRLF
# content lines of at most 75 octets, folded lines unfolded, nested
# BEGIN/END components, parameters and escaped TEXT values. Malformed
# input raises, so a spec that reads a file proves it parses.
module MailingSpec
  # One component: its name, its properties by name, its children.
  Component =
    ::Data.define(:name, :properties, :components) do
      # The raw value of the first property of that name.
      def [](name) = property(name).value

      # The first property of that name; KeyError when there is none.
      def property(name) = (properties[name] || raise(::KeyError, "no #{name} in #{self.name}")).first

      # A TEXT value unescaped (RFC 5545 3.3.11).
      def text(name)
        self[name].gsub(/\\([\\;,nN])/) { ::Regexp.last_match(1).casecmp?('n') ? "\n" : ::Regexp.last_match(1) }
      end

      # The first child component of that name.
      def component(name) = components.find { |child| child.name == name }
    end
  public_constant :Component

  # One content line: name, parameters (name => value), raw value.
  Property = ::Data.define(:name, :params, :value)
  public_constant :Property

  # Reads iCalendar text into its one top-level Component (mail:V1).
  module IcalReader
    LINE = /\A(?<name>[A-Z0-9-]+)(?<params>(?:;[A-Z0-9-]+=(?:"[^"]*"|[^";:,]*))*):(?<value>.*)\z/i
    PARAM = /;([A-Z0-9-]+)=("[^"]*"|[^";:,]*)/i
    public_constant :LINE, :PARAM

    module_function

    # The calendar in `text`; ArgumentError when it is not RFC 5545.
    def parse(text)
      raise(::ArgumentError, 'every line must end in CRLF') unless text.end_with?("\r\n") && !text.match?(/(?<!\r)\n/)
      raise(::ArgumentError, 'a line is over 75 octets') if text.split("\r\n").any? { |line| line.bytesize > 75 }

      read(text.gsub(/\r\n[ \t]/, '').split("\r\n"))
    end

    # Unfolded lines into a component tree.
    def read(lines)
      stack = [::MailingSpec::Component.new(name: 'ROOT', properties: {}, components: [])]
      lines.each { |line| step(stack, content(line)) }
      raise(::ArgumentError, 'unclosed component') unless stack.one?

      stack.first.components.sole
    end

    # One content line applied to the open components.
    def step(stack, property)
      case property.name
      when 'BEGIN' then stack.push(::MailingSpec::Component.new(name: property.value, properties: {}, components: []))
      when 'END' then close(stack, property.value)
      else (stack.last.properties[property.name] ||= []) << property
      end
    end

    # Closes the innermost component, which must carry that name.
    def close(stack, name)
      closed = stack.pop
      raise(::ArgumentError, "END:#{name} closes #{closed.name}") unless closed.name == name && stack.any?

      stack.last.components << closed
    end

    # One unfolded line as a Property.
    def content(line)
      match = ::MailingSpec::IcalReader::LINE.match(line)
      raise(::ArgumentError, "not a content line: #{line.inspect}") unless match

      ::MailingSpec::Property.new(name: match[:name].upcase, params: params(match[:params]), value: match[:value])
    end

    # `;NAME=value` pairs by upper-case name, quotes dropped.
    def params(text)
      text.scan(::MailingSpec::IcalReader::PARAM).to_h { |key, value| [key.upcase, value.delete('"')] }
    end
  end
end
