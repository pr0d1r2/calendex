package mail

import (
	"bytes"
	"crypto/rand"
	"encoding/base64"
	"io"
	"mime"
	"mime/multipart"
	"mime/quotedprintable"
	"net/textproto"
	"time"
)

const (
	icsName     = "invite.ics"
	base64Width = 76 // characters a base64 line holds (RFC 2045 6.8).
	textType    = "text/plain; charset=UTF-8"
	typeField   = "Content-Type"
	codingField = "Content-Transfer-Encoding"
)

// message is one plain text mail to one recipient, with the .ics as an
// invite.ics attachment when ics is set (rails mail README).
type message struct {
	from    string
	to      string
	subject string
	body    string
	ics     string
	method  Method
}

// bytes is the message as it goes on the wire: CRLF lines, UTF-8 subject
// as an RFC 2047 word, text quoted-printable, the .ics base64.
func (msg message) bytes(now time.Time) []byte {
	var out bytes.Buffer

	head := textproto.MIMEHeader{}
	head.Set("Date", now.Format(time.RFC1123Z))
	head.Set("From", msg.from)
	head.Set("To", msg.to)
	head.Set("Message-ID", "<"+rand.Text()+"@calendex>")
	head.Set("Subject", mime.QEncoding.Encode("utf-8", msg.subject))
	head.Set("MIME-Version", "1.0")

	if msg.ics == "" {
		head.Set(typeField, textType)
		head.Set(codingField, "quoted-printable")
		writeHeader(&out, head)
		writeText(&out, msg.body)

		return out.Bytes()
	}

	parts := multipart.NewWriter(&out)
	head.Set(typeField, mime.FormatMediaType("multipart/mixed", map[string]string{"boundary": parts.Boundary()}))
	writeHeader(&out, head)
	msg.writeParts(parts)

	return out.Bytes()
}

// writeParts writes the text part, then the .ics as invite.ics.
func (msg message) writeParts(parts *multipart.Writer) {
	text, _ := parts.CreatePart(textproto.MIMEHeader{
		typeField:   {textType},
		codingField: {"quoted-printable"},
	})
	writeText(text, msg.body)

	invite, _ := parts.CreatePart(textproto.MIMEHeader{
		typeField: {mime.FormatMediaType("text/calendar", map[string]string{
			"charset": "UTF-8", "method": string(msg.method), "name": icsName,
		})},
		codingField:           {"base64"},
		"Content-Disposition": {mime.FormatMediaType("attachment", map[string]string{"filename": icsName})},
	})
	writeBase64(invite, msg.ics)

	_ = parts.Close()
}

// writeHeader writes head in a fixed order, then the blank line.
func writeHeader(out *bytes.Buffer, head textproto.MIMEHeader) {
	for _, name := range []string{
		"Date", "From", "To", "Message-ID", "Subject", "MIME-Version", typeField, codingField,
	} {
		out.WriteString(name + ": " + head.Get(name) + "\r\n")
	}

	out.WriteString("\r\n")
}

// writeText writes body quoted-printable; its \n line ends go out as CRLF.
func writeText(out io.Writer, body string) {
	encoder := quotedprintable.NewWriter(out)
	_, _ = encoder.Write([]byte(body))
	_ = encoder.Close()
}

// writeBase64 writes data base64 in 76-character CRLF lines.
func writeBase64(out io.Writer, data string) {
	encoded := base64.StdEncoding.EncodeToString([]byte(data))
	for len(encoded) > base64Width {
		_, _ = out.Write([]byte(encoded[:base64Width] + "\r\n"))
		encoded = encoded[base64Width:]
	}

	_, _ = out.Write([]byte(encoded + "\r\n"))
}
