package mail

import (
	"context"
	"errors"
	"fmt"
	"net"
	"net/smtp"
	"time"
)

// sendTimeout bounds one SMTP conversation, so a stuck server cannot hold
// the caller's job or request.
const sendTimeout = 30 * time.Second

// send delivers msg to one recipient in one SMTP conversation (.:C7),
// with AUTH PLAIN only when SMTP_URL names a user.
func (s smtpSettings) send(ctx context.Context, from, to string, msg []byte) error {
	ctx, cancel := context.WithTimeout(ctx, sendTimeout)
	defer cancel()

	var dialer net.Dialer

	conn, err := dialer.DialContext(ctx, "tcp", s.addr)
	if err != nil {
		return fmt.Errorf("mail: smtp: %w", err)
	}

	deadline, _ := ctx.Deadline()
	_ = conn.SetDeadline(deadline)

	client, err := smtp.NewClient(conn, s.host)
	if err != nil {
		_ = conn.Close()

		return fmt.Errorf("mail: smtp: %w", err)
	}
	defer client.Close() //nolint:errcheck // after Quit the connection is already closed.

	var auth smtp.Auth
	if s.user != "" {
		auth = smtp.PlainAuth("", s.user, s.password, s.host)
	}

	err = converse(client, auth, from, to, msg)
	if err != nil {
		return fmt.Errorf("mail: smtp: %w", err)
	}

	return nil
}

// converse runs AUTH (when given), MAIL, RCPT, DATA, then QUIT.
func converse(client *smtp.Client, auth smtp.Auth, from, to string, msg []byte) error {
	if auth != nil {
		err := client.Auth(auth)
		if err != nil {
			return fmt.Errorf("auth: %w", err)
		}
	}

	err := client.Mail(from)
	if err != nil {
		return fmt.Errorf("mail from: %w", err)
	}

	err = client.Rcpt(to)
	if err != nil {
		return fmt.Errorf("rcpt to: %w", err)
	}

	data, err := client.Data()
	if err != nil {
		return fmt.Errorf("data: %w", err)
	}

	_, err = data.Write(msg)

	err = errors.Join(err, data.Close())
	if err != nil {
		return fmt.Errorf("data: %w", err)
	}

	// The server took the message at the end of DATA; a failed QUIT must
	// not make the caller's job retry and send it twice.
	_ = client.Quit()

	return nil
}
