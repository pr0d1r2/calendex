package mail

import (
	"encoding/base64"
	"io"
	"mime"
	"mime/multipart"
	"mime/quotedprintable"
	"net/mail"
	"strings"
	"testing"
	"time"
)

// received is a message read back with the standard library's MIME
// readers: decoded headers, the text part and the .ics part.
type received struct {
	header     mail.Header
	subject    string
	text       string
	ics        string // the decoded attachment; empty when there is none.
	icsType    string
	icsMethod  string
	icsName    string
	partsCount int
}

func readMail(t *testing.T, raw string) received {
	t.Helper()

	msg, err := mail.ReadMessage(strings.NewReader(raw))
	if err != nil {
		t.Fatal(err)
	}

	subject, err := new(mime.WordDecoder).DecodeHeader(msg.Header.Get("Subject"))
	if err != nil {
		t.Fatal(err)
	}

	got := received{header: msg.Header, subject: subject}

	kind, params, err := mime.ParseMediaType(msg.Header.Get("Content-Type"))
	if err != nil {
		t.Fatal(err)
	}

	if kind == "text/plain" {
		got.text = decodeBody(t, msg.Header.Get("Content-Transfer-Encoding"), msg.Body)
		got.partsCount = 1

		return got
	}

	parts := multipart.NewReader(msg.Body, params["boundary"])
	for {
		part, err := parts.NextRawPart()
		if err == io.EOF {
			return got
		}

		if err != nil {
			t.Fatal(err)
		}

		got.partsCount++
		body := decodeBody(t, part.Header.Get("Content-Transfer-Encoding"), part)

		partType, partParams, _ := mime.ParseMediaType(part.Header.Get("Content-Type"))
		if partType == "text/plain" {
			got.text = body

			continue
		}

		_, disposition, _ := mime.ParseMediaType(part.Header.Get("Content-Disposition"))
		got.ics, got.icsType, got.icsMethod, got.icsName = body, partType, partParams["method"], disposition["filename"]
	}
}

func decodeBody(t *testing.T, encoding string, body io.Reader) string {
	t.Helper()

	switch encoding {
	case "quoted-printable":
		body = quotedprintable.NewReader(body)
	case "base64":
		body = base64.NewDecoder(base64.StdEncoding, body)
	default:
		t.Fatalf("unexpected transfer encoding %q", encoding)
	}

	data, err := io.ReadAll(body)
	if err != nil {
		t.Fatal(err)
	}

	return string(data)
}

var sent = time.Date(2026, 12, 1, 8, 15, 30, 0, time.UTC) //nolint:gochecknoglobals // the tests' fixed now.

func TestMessageIsPlainTextWithHeaders(t *testing.T) {
	msg := message{from: DefaultOwnerEmail, to: bookerEmail, subject: "Hello", body: "Line one.\n\nLine two.\n"}

	got := readMail(t, string(msg.bytes(sent)))

	if got.header.Get("From") != DefaultOwnerEmail || got.header.Get("To") != bookerEmail ||
		got.subject != "Hello" || got.header.Get("Date") != "Tue, 01 Dec 2026 08:15:30 +0000" ||
		got.header.Get("MIME-Version") != "1.0" || !strings.HasSuffix(got.header.Get("Message-ID"), "@calendex>") {
		t.Fatalf("header = %v", got.header)
	}

	if got.text != "Line one.\r\n\r\nLine two.\r\n" || got.partsCount != 1 {
		t.Fatalf("text = %q, parts = %d", got.text, got.partsCount)
	}
}

func TestMessageEncodesAUTF8Subject(t *testing.T) {
	msg := message{from: "o@example.com", to: "a@example.com", subject: "Confirmed: Café\nnext", body: "ż\n"}

	raw := string(msg.bytes(sent))
	got := readMail(t, raw)

	if got.subject != "Confirmed: Café\nnext" || got.text != "ż\r\n" {
		t.Fatalf("subject = %q, text = %q", got.subject, got.text)
	}

	if strings.ContainsAny(raw, "żé") {
		t.Fatal("8-bit octets on the wire")
	}
}

func TestMessageAttachesTheICSAsInviteICS(t *testing.T) {
	ics := strings.Repeat("BEGIN:VCALENDAR żółć\r\n", 10)
	msg := message{
		from: "o@example.com", to: "a@example.com", subject: "S", body: "Body.\n", ics: ics, method: MethodCancel,
	}

	got := readMail(t, string(msg.bytes(sent)))

	if got.partsCount != 2 || got.text != "Body.\r\n" {
		t.Fatalf("parts = %d, text = %q", got.partsCount, got.text)
	}

	if got.ics != ics || got.icsType != "text/calendar" || got.icsMethod != "CANCEL" || got.icsName != "invite.ics" {
		t.Fatalf("attachment = %q %q %q %q", got.icsType, got.icsMethod, got.icsName, got.ics)
	}
}
