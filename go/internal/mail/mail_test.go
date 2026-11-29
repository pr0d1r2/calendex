package mail

import (
	"errors"
	"strings"
	"testing"
	"time"
)

const fullMoment = "Intro call, Monday 7 December 2026, 10:00-10:30 (Europe/Warsaw)"

// mailerFor is a Mailer sending to server, from owner@example.com, at sent.
// ownerTo is the SMTP RCPT line of the owner's copy.
const ownerTo = "TO:<owner@example.com>"

func mailerFor(t *testing.T, server *fakeSMTP) *Mailer {
	t.Helper()

	mailer, err := New(Config{OwnerEmail: DefaultOwnerEmail, SMTPURL: server.url("")})
	if err != nil {
		t.Fatal(err)
	}

	mailer.now = func() time.Time { return sent }

	return mailer
}

func TestNewRefusesAnUnreadableSMTPURL(t *testing.T) {
	_, err := New(Config{SMTPURL: "nowhere"})
	if !errors.Is(err, ErrSMTPURL) {
		t.Fatalf("err = %v, want ErrSMTPURL", err)
	}
}

func TestNewReadsTheConfig(t *testing.T) {
	mailer, err := New(ConfigFromEnv(func(string) string { return "" }))
	if err != nil {
		t.Fatal(err)
	}

	if mailer.OwnerEmail() != DefaultOwnerEmail || mailer.smtp.addr != "localhost:1025" {
		t.Fatalf("mailer = %+v", mailer)
	}
}

// mail:V2: the magic link's recipient, subject and body tokens.
func TestDeliverLoginSendsTheMagicLink(t *testing.T) {
	server := startSMTP(t, false, nil)

	login := Login{Email: DefaultOwnerEmail, URL: "http://localhost:3101/login/t0k3n"}

	err := mailerFor(t, server).DeliverLogin(t.Context(), login)
	if err != nil {
		t.Fatal(err)
	}

	sent := server.deliveries()
	if len(sent) != 1 || strings.Join(sent[0].to, ",") != ownerTo {
		t.Fatalf("deliveries = %+v", sent)
	}

	got := readMail(t, sent[0].data)
	if got.header.Get("From") != DefaultOwnerEmail || got.header.Get("To") != DefaultOwnerEmail ||
		got.subject != "Your calendex sign-in link" || got.ics != "" ||
		!strings.Contains(got.text, "Sign in to calendex: http://localhost:3101/login/t0k3n") ||
		!strings.Contains(got.text, "once, within 15 minutes") {
		t.Fatalf("mail = %+v", got)
	}
}

// kindCase is what one booking kind must say (mail:V2).
type kindCase struct{ verb, booker, owner, method string }

// mail:V2: recipient, subject and body tokens for every booking kind.
func TestDeliverBookingSendsEveryKindToBookerAndOwner(t *testing.T) {
	for kind, tc := range map[Kind]kindCase{
		Confirmation: {"Confirmed", "Your booking is confirmed.", "booked a meeting with you.", "REQUEST"},
		Reschedule:   {"Rescheduled", "Your booking has moved to a new time.", "moved their booking.", "REQUEST"},
		Cancel:       {"Cancelled", "Your booking is cancelled.", "cancelled their booking.", "CANCEL"},
		Reminder:     {"Reminder", "Your booking starts in 24 hours.", "Your meeting with Ada Lovelace", ""},
	} {
		t.Run(string(kind), func(t *testing.T) {
			server := startSMTP(t, false, nil)

			for _, to := range []Recipient{Booker, Owner} {
				err := mailerFor(t, server).DeliverBooking(t.Context(), kind, sampleBooking(), to)
				if err != nil {
					t.Fatal(err)
				}
			}

			sent := server.deliveries()
			if len(sent) != 2 || sent[0].to[0] != "TO:<ada@example.com>" || sent[1].to[0] != ownerTo {
				t.Fatalf("deliveries = %+v", sent)
			}

			checkBookerCopy(t, tc, readMail(t, sent[0].data))
			checkOwnerCopy(t, tc, readMail(t, sent[1].data))
		})
	}
}

func checkHeader(t *testing.T, tc kindCase, got received) {
	t.Helper()

	if got.header.Get("From") != DefaultOwnerEmail || got.subject != tc.verb+": "+fullMoment ||
		got.icsMethod != tc.method {
		t.Errorf("mail = %+v", got)
	}
}

func checkBookerCopy(t *testing.T, tc kindCase, got received) {
	t.Helper()
	checkHeader(t, tc, got)

	for _, token := range []string{
		tc.booker, "When: " + fullMoment, "meet.google.com/abc-defg-hij",
		"Reschedule or cancel: http://localhost:3101/b/abc123",
	} {
		if !strings.Contains(got.text, token) {
			t.Errorf("booker text lacks %q: %q", token, got.text)
		}
	}
}

func checkOwnerCopy(t *testing.T, tc kindCase, got received) {
	t.Helper()
	checkHeader(t, tc, got)

	if !strings.Contains(got.text, tc.owner) || !strings.Contains(got.text, bookerEmail) ||
		strings.Contains(got.text, "/b/abc123") {
		t.Errorf("owner text = %q", got.text)
	}
}

// mail:V1, .:V7: the attached .ics reads back with the booking SEQUENCE.
func TestDeliverBookingAttachesTheICS(t *testing.T) {
	for kind, want := range map[Kind]string{
		Confirmation: "REQUEST 42 1", Reschedule: "REQUEST 42 1", Cancel: "CANCEL 42 1",
	} {
		t.Run(string(kind), func(t *testing.T) {
			server := startSMTP(t, false, nil)
			booking := sampleBooking()
			booking.Sequence = 1

			for _, to := range []Recipient{Booker, Owner} {
				err := mailerFor(t, server).DeliverBooking(t.Context(), kind, booking, to)
				if err != nil {
					t.Fatal(err)
				}
			}

			for _, delivery := range server.deliveries() {
				got := readMail(t, delivery.data)
				cal := parseICal(t, got.ics)
				event := cal.event(t)

				line := strings.Join([]string{cal.get(t, "METHOD"), event.get(t, "UID"), event.get(t, "SEQUENCE")}, " ")
				if line != want || got.icsName != "invite.ics" || got.icsType != "text/calendar" ||
					event.get(t, "DTSTAMP") != "20261201T081530Z" {
					t.Errorf("invite = %q, %+v", line, got)
				}
			}
		})
	}
}

func TestDeliverBookingSendsNoICSWithAReminder(t *testing.T) {
	server := startSMTP(t, false, nil)

	for _, to := range []Recipient{Booker, Owner} {
		err := mailerFor(t, server).DeliverBooking(t.Context(), Reminder, sampleBooking(), to)
		if err != nil {
			t.Fatal(err)
		}
	}

	for _, delivery := range server.deliveries() {
		if got := readMail(t, delivery.data); got.partsCount != 1 || got.ics != "" {
			t.Fatalf("reminder = %+v", got)
		}
	}
}

func TestDeliverBookingRefusesAnUnknownKind(t *testing.T) {
	server := startSMTP(t, false, nil)

	err := mailerFor(t, server).DeliverBooking(t.Context(), "invoice", sampleBooking(), Booker)
	if !errors.Is(err, ErrKind) || !strings.Contains(err.Error(), "invoice") || len(server.deliveries()) != 0 {
		t.Fatalf("err = %v", err)
	}
}

func TestDeliverBookingRefusesAnUnknownZone(t *testing.T) {
	server := startSMTP(t, false, nil)
	booking := sampleBooking()
	booking.TimeZone = "Mars/Olympus"

	err := mailerFor(t, server).DeliverBooking(t.Context(), Confirmation, booking, Booker)
	if err == nil {
		t.Fatal("DeliverBooking accepted an unknown zone")
	}
}

func TestDeliverBookingReportsARefusedCopy(t *testing.T) {
	server := startSMTP(t, false, map[string]string{stepMail: "550 no sender"})

	err := mailerFor(t, server).DeliverBooking(t.Context(), Cancel, sampleBooking(), Owner)
	if err == nil {
		t.Fatal("DeliverBooking hid a refused recipient")
	}
}

// .:V6, review bug 5: each copy is its own send, so a retry of the
// owner's copy never mails the booker again.
func TestDeliverBookingSendsOnlyTheCopyAsked(t *testing.T) {
	server := startSMTP(t, false, nil)

	err := mailerFor(t, server).DeliverBooking(t.Context(), Confirmation, sampleBooking(), Owner)

	sent := server.deliveries()
	if err != nil || len(sent) != 1 || sent[0].to[0] != ownerTo {
		t.Fatalf("DeliverBooking(Owner) = %v, sent %+v; want the owner's copy only", err, sent)
	}
}

func TestICSUsesTheOwnerAsOrganizerAndNowAsStamp(t *testing.T) {
	mailer := mailerFor(t, startSMTP(t, false, nil))

	text, err := mailer.ICS(sampleBooking(), MethodCancel, 6)
	if err != nil {
		t.Fatal(err)
	}

	event := parseICal(t, text).event(t)
	if event.get(t, "ORGANIZER") != "mailto:owner@example.com" || event.get(t, "DTSTAMP") != "20261201T081530Z" ||
		event.get(t, "SEQUENCE") != "6" {
		t.Fatalf("event = %+v", event)
	}
}
