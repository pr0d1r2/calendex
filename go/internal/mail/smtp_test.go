package mail

import (
	"context"
	"encoding/base64"
	"errors"
	"io"
	"net"
	"net/textproto"
	"strings"
	"sync"
	"testing"
)

// The steps a fakeSMTP can be told to refuse.
const (
	stepGreet = "GREET"
	stepAuth  = "AUTH"
	stepMail  = "MAIL"
	stepRcpt  = "RCPT"
	stepData  = "DATA"
	stepDot   = "DOT"
	stepQuit  = "QUIT"
)

// delivery is one message a fakeSMTP server accepted.
type delivery struct {
	auth string // the decoded AUTH PLAIN response, if any.
	from string
	to   []string
	data string // the message as received, dot-unstuffed, CRLF lines.
}

// fakeSMTP is an in-process SMTP server: it accepts what net/smtp sends,
// records each message, and replies `replies[verb]` instead of success
// for a verb named there (greeting: stepGreet, end of data: stepDot).
type fakeSMTP struct {
	addr    string
	auth    bool
	replies map[string]string

	mu   sync.Mutex
	sent []delivery
}

// startSMTP serves a fakeSMTP until the test ends.
func startSMTP(t *testing.T, auth bool, replies map[string]string) *fakeSMTP {
	t.Helper()

	listener, err := new(net.ListenConfig).Listen(t.Context(), "tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}

	server := &fakeSMTP{addr: listener.Addr().String(), auth: auth, replies: replies}

	var running sync.WaitGroup

	t.Cleanup(func() {
		_ = listener.Close()

		running.Wait()
	})

	running.Go(func() {
		for {
			conn, err := listener.Accept()
			if err != nil {
				return
			}

			running.Go(func() { server.serve(conn) })
		}
	})

	return server
}

// deliveries is what the server accepted so far.
func (s *fakeSMTP) deliveries() []delivery {
	s.mu.Lock()
	defer s.mu.Unlock()

	return append([]delivery(nil), s.sent...)
}

// url is the SMTP_URL of this server, with userinfo when given.
func (s *fakeSMTP) url(userinfo string) string {
	return "smtp://" + userinfo + s.addr
}

func (s *fakeSMTP) reply(text *textproto.Conn, verb, success string) bool {
	answer, failing := s.replies[verb]
	if !failing {
		answer = success
	}

	_ = text.PrintfLine("%s", answer)

	return !failing
}

func (s *fakeSMTP) serve(conn net.Conn) {
	text := textproto.NewConn(conn)
	defer func() { _ = text.Close() }()

	if !s.reply(text, stepGreet, "220 fake ESMTP") {
		return
	}

	var current delivery

	for {
		line, err := text.ReadLine()
		if err != nil || !s.handle(text, line, &current) {
			return
		}
	}
}

// handle answers one command line; false ends the conversation.
func (s *fakeSMTP) handle(text *textproto.Conn, line string, current *delivery) bool {
	verb, arg, _ := strings.Cut(line, " ")
	verb = strings.ToUpper(verb)

	switch verb {
	case "EHLO":
		s.ehlo(text)
	case stepAuth:
		current.auth = decodePlain(arg)

		s.reply(text, verb, "235 2.7.0 authenticated")
	case stepMail:
		current.from = arg

		s.reply(text, verb, "250 ok")
	case stepRcpt:
		current.to = append(current.to, arg)

		s.reply(text, verb, "250 ok")
	case stepData:
		s.data(text, current)
	case stepQuit:
		s.reply(text, verb, "221 bye")

		return false
	default:
		_ = text.PrintfLine("250 ok")
	}

	return true
}

func (s *fakeSMTP) ehlo(text *textproto.Conn) {
	if s.auth {
		_ = text.PrintfLine("250-fake")
		_ = text.PrintfLine("250 AUTH PLAIN")

		return
	}

	_ = text.PrintfLine("250 fake")
}

func (s *fakeSMTP) data(text *textproto.Conn, current *delivery) {
	if !s.reply(text, stepData, "354 go on") {
		return
	}

	raw, _ := io.ReadAll(text.DotReader())
	current.data = strings.ReplaceAll(string(raw), "\n", "\r\n")

	if s.reply(text, stepDot, "250 queued") {
		s.mu.Lock()
		s.sent = append(s.sent, *current)
		s.mu.Unlock()
	}

	*current = delivery{}
}

// decodePlain reads `PLAIN <base64>` as `user:password`.
func decodePlain(arg string) string {
	_, encoded, _ := strings.Cut(arg, " ")
	raw, _ := base64.StdEncoding.DecodeString(encoded)
	parts := strings.Split(string(raw), "\x00")

	return strings.Join(parts[1:], ":")
}

func settingsFor(t *testing.T, raw string) smtpSettings {
	t.Helper()

	settings, err := parseSMTPURL(raw)
	if err != nil {
		t.Fatal(err)
	}

	return settings
}

func TestSendDeliversOneMessageToOneRecipient(t *testing.T) {
	server := startSMTP(t, false, nil)

	err := settingsFor(t, server.url("")).send(t.Context(), "owner@example.com", "ada@example.com", []byte("Hi\r\n"))
	if err != nil {
		t.Fatal(err)
	}

	got := server.deliveries()
	if len(got) != 1 || got[0].from != "FROM:<owner@example.com>" || len(got[0].to) != 1 ||
		got[0].to[0] != "TO:<ada@example.com>" || got[0].data != "Hi\r\n" || got[0].auth != "" {
		t.Fatalf("deliveries = %+v", got)
	}
}

func TestSendAuthenticatesWhenTheURLNamesAUser(t *testing.T) {
	server := startSMTP(t, true, nil)

	settings := settingsFor(t, server.url("me%40x:p%2Fw@"))

	err := settings.send(t.Context(), "o@example.com", "a@example.com", []byte("Hi\r\n"))
	if err != nil {
		t.Fatal(err)
	}

	got := server.deliveries()
	if len(got) != 1 || got[0].auth != "me@x:p/w" {
		t.Fatalf("deliveries = %+v", got)
	}
}

func TestSendIgnoresAFailedQuitOnceTheMessageIsTaken(t *testing.T) {
	server := startSMTP(t, false, map[string]string{stepQuit: "500 no"})

	err := settingsFor(t, server.url("")).send(t.Context(), "o@example.com", "a@example.com", []byte("Hi\r\n"))
	if err != nil || len(server.deliveries()) != 1 {
		t.Fatalf("err = %v, deliveries = %d", err, len(server.deliveries()))
	}
}

func TestSendReportsEachFailingStep(t *testing.T) {
	for name, tc := range map[string]struct {
		auth    bool
		user    string
		replies map[string]string
	}{
		"greeting": {replies: map[string]string{stepGreet: "554 go away"}},
		"auth":     {auth: true, user: "me:pw@", replies: map[string]string{stepAuth: "535 bad credentials"}},
		"mail":     {replies: map[string]string{stepMail: "550 no sender"}},
		"rcpt":     {replies: map[string]string{stepRcpt: "550 no such user"}},
		"data":     {replies: map[string]string{stepData: "554 no data"}},
		"end":      {replies: map[string]string{stepDot: "554 rejected"}},
	} {
		t.Run(name, func(t *testing.T) {
			server := startSMTP(t, tc.auth, tc.replies)

			err := settingsFor(t, server.url(tc.user)).send(t.Context(), "o@example.com", "a@example.com", []byte("Hi\r\n"))
			if err == nil || len(server.deliveries()) != 0 {
				t.Fatalf("err = %v, deliveries = %d", err, len(server.deliveries()))
			}
		})
	}
}

func TestSendReportsAServerItCannotReach(t *testing.T) {
	listener, err := new(net.ListenConfig).Listen(t.Context(), "tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}

	addr := listener.Addr().String()
	_ = listener.Close()

	err = settingsFor(t, "smtp://"+addr).send(t.Context(), "o@example.com", "a@example.com", []byte("Hi\r\n"))
	if err == nil {
		t.Fatal("send to a closed port succeeded")
	}
}

func TestSendGivesUpWhenTheContextEnds(t *testing.T) {
	ctx, cancel := context.WithCancel(t.Context())
	cancel()

	err := settingsFor(t, startSMTP(t, false, nil).url("")).send(ctx, "o@example.com", "a@example.com", nil)
	if !errors.Is(err, context.Canceled) {
		t.Fatalf("err = %v, want context.Canceled", err)
	}
}
