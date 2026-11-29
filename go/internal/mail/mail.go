package mail

import (
	"context"
	"errors"
	"fmt"
	"time"
)

// Kind is a booking mail kind (root §I mail).
type Kind string

// The booking mail kinds; each goes to the booker and, as its own
// message, to the owner. The magic link is DeliverLogin's.
const (
	Confirmation Kind = "confirmation"
	Reschedule   Kind = "reschedule"
	Cancel       Kind = "cancel"
	Reminder     Kind = "reminder"
)

// Recipient is whom one copy of a booking mail goes to.
type Recipient int

// The two copies of every booking mail, each its own message and send.
const (
	Booker Recipient = iota
	Owner
)

// ErrKind reports a mail kind the node does not send.
var ErrKind = errors.New("mail: no mail kind")

// Booking is a booking as mail sees it (mail §I). Mail depends on no node
// (go/internal C1), so booking and reminder build it from their records.
// Times are UTC instants (.:V4); TimeZone is the booker's IANA zone, in
// which the mail shows them. URL (the booker's /b/:token page) and
// MeetURL may be empty: the raw token exists only while the booker's
// request runs (.:V9), the Meet link only once the calendar insert
// succeeded (.:V6); MeetFailed says the insert was tried and failed, which
// the owner's copy reports. Sequence is the .ics SEQUENCE (.:V7).
type Booking struct {
	ID       int64
	Title    string
	StartAt  time.Time
	EndAt    time.Time
	Name     string
	Email    string
	TimeZone string
	URL      string
	MeetURL  string
	Sequence int
	// MeetFailed: the calendar insert failed on its last attempt (.:V6).
	MeetFailed bool
}

// Login is a magic link as mail sees it (mail §I): auth builds the
// absolute /login/:token URL and decides the email is the owner's (.:V9).
type Login struct {
	Email string
	URL   string
}

// Mailer sends the node's mail over SMTP (.:C7), from the owner.
// Delivery is synchronous: callers send from their own job or request.
type Mailer struct {
	owner string
	smtp  smtpSettings
	now   func() time.Time
}

// New is a Mailer for cfg; it refuses an SMTP_URL it cannot read.
func New(cfg Config) (*Mailer, error) {
	settings, err := parseSMTPURL(cfg.SMTPURL)
	if err != nil {
		return nil, err
	}

	return &Mailer{owner: cfg.OwnerEmail, smtp: settings, now: time.Now}, nil
}

// OwnerEmail is CALENDEX_OWNER_EMAIL: sender, owner copies, ORGANIZER.
func (m *Mailer) OwnerEmail() string { return m.owner }

// ICS is the RFC 5545 text for booking (mail §I, .:V7), DTSTAMP now; it
// refuses a method other than REQUEST or CANCEL.
func (m *Mailer) ICS(booking Booking, method Method, sequence int) (string, error) {
	return buildICS(booking, method, sequence, m.owner, m.now())
}

// DeliverLogin sends the magic link to the login's address (.:V9).
func (m *Mailer) DeliverLogin(ctx context.Context, login Login) error {
	msg := message{to: login.Email, subject: loginSubject, body: loginBody(login)}

	return m.send(ctx, msg)
}

// DeliverBooking sends kind's copy for to, the booker or the owner: one
// message, so a failed copy is retried alone and the other never goes
// twice (.:V6). Confirmation and reschedule carry a METHOD:REQUEST .ics,
// cancel a METHOD:CANCEL one, all with booking.Sequence; the reminder
// none (.:V8).
func (m *Mailer) DeliverBooking(ctx context.Context, kind Kind, booking Booking, to Recipient) error {
	words, ok := wordingFor(kind)
	if !ok {
		return fmt.Errorf("%w %q", ErrKind, kind)
	}

	when, err := moment(booking)
	if err != nil {
		return err
	}

	var invite string
	if words.method != "" {
		invite, _ = m.ICS(booking, words.method, booking.Sequence)
	}

	owner := to == Owner

	return m.send(ctx, message{
		to:      m.recipient(booking, owner),
		subject: words.subject + ": " + when,
		body:    noticeBody(words, booking, when, owner),
		ics:     invite,
		method:  words.method,
	})
}

func (m *Mailer) recipient(booking Booking, owner bool) string {
	if owner {
		return m.owner
	}

	return booking.Email
}

func (m *Mailer) send(ctx context.Context, msg message) error {
	msg.from = m.owner

	return m.smtp.send(ctx, msg.from, msg.to, msg.bytes(m.now()))
}
